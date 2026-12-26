#!/usr/bin/env bash
# Bateria de regressao do piso.py. Uso: testes/piso.sh [caminho do piso.py]
# Precisa de bash, python3, git e date do GNU (coreutils).
RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
P=${1:-$RAIZ/scripts/piso.py}
G=${GIT_REAL:-$(type -a -P git | while IFS= read -r c; do sed -n 2p "$c" 2>/dev/null | grep -q "^# Guarda da esteira" || { echo "$c"; break; }; done)}
W=$(mktemp -d)
OK=$(date -d '+30 days' +%F); LONGE=$(date -d '+200 days' +%F); VELHA=$(date -d '-3 days' +%F)
falhas=0; total=0
unset PISO_BASE GITHUB_BASE_REF   # no CI elas apontam para o repositorio da esteira, nao para os de teste
ANTIGA='piso-ok(''2020-01-01)'   # em variavel, para nao contar como excecao vencida deste repositorio

novo() { d=$W/$1; mkdir -p "$d"; cd "$d" || exit 9; $G init -q -b main; $G config user.name t; $G config user.email t@t; }
base() { $G add -A; $G commit -qm base --allow-empty; $G switch -qc feat; }
esc() { mkdir -p "$(dirname "$1")"; printf '%b' "$2" > "$1"; }
# espera <codigo> <padrao ou -> <descricao> [args do piso...]; sem args usa --staged depois de git add -A
espera() {
  local cod=$1 pad=$2 desc=$3; shift 3
  [ $# = 0 ] && { $G add -A; set -- --staged; }
  local out; out=$(python3 "$P" "$@" 2>&1); local rc=$?
  total=$((total+1))
  if [ "$rc" != "$cod" ] || { [ "$pad" != - ] && ! grep -qE -- "$pad" <<<"$out"; }; then
    falhas=$((falhas+1)); echo "FALHA: $desc (rc=$rc, esperado $cod${pad:+ / $pad})"; echo "$out" | sed 's/^/    /' | head -8
  fi
}

# 1 latin-1
novo latin1; esc a.txt x; base; printf 'Opera\xe7\xe3o\n' > src.csv; espera 0 - "latin-1 limpo"
printf 'it.skip("\xe7", () => {})\n' > a.test.js; espera 1 teste-pulado "latin-1 com skip"
# 2 acento no nome
novo acento; esc a.txt x; base; esc "tests/validação.test.js" 'it.skip("x", () => {})\n'; espera 1 'validação.test.js:1:' "acento no nome"
# 3 config de diff do usuario
novo diffcfg; esc a.txt x; base; esc tests/a.test.js 'it.skip("x")\n'
for c in diff.noprefix diff.mnemonicPrefix; do $G config $c true; espera 1 teste-pulado "$c"; $G config --unset $c; done
$G config diff.external /bin/true; espera 1 teste-pulado "diff.external"; $G config --unset diff.external
# 4 fit
novo fit; esc a.txt x; base
esc src/treino.py 'model.fit(X, y)\ndef fit(self, X):\n    pass_ = 1\n'; esc tests/test_calib.py 'from calib import fit\nparams = fit([1, 2], [2, 4])\n'
espera 0 - "fit em python (codigo e teste)"
esc tests/a.test.js 'fit("x", () => {})\n'; espera 1 teste-pulado "fit em teste js"
novo fitrb; esc a.txt x; base; esc spec/a_spec.rb "fit 'faz x' do\nend\n"; espera 1 teste-pulado "fit em rspec sem parenteses"
# 5 limiar
novo limiar; esc src/editor.ts 'const MAX_LINES = 200\n'; esc .coveragerc '[report]\nfail_under = 90\n'
esc pyproject.toml '[tool.ruff.lint.pylint]\nmax-branches = 15\nmax-statements = 60\n'
esc jest.config.js 'module.exports = { coverageThreshold: { global: { branches: 80 } } }\n'; esc scripts/test.sh 'pytest --cov-fail-under=90\n'; base
esc src/editor.ts 'const MAX_LINES = 120\n'; esc pyproject.toml '[tool.ruff.lint.pylint]\nmax-branches = 12\nmax-statements = 50\n'
espera 0 - "limiar: .ts e apertar max-branches nao contam"
esc .coveragerc '[report]\nfail_under = 60\n'; espera 1 'coveragerc.*limiar-baixado' ".coveragerc baixado"
$G checkout -q -- .coveragerc 2>/dev/null; $G reset -q; $G checkout -q -- .coveragerc
esc jest.config.js 'module.exports = { coverageThreshold: { global: { branches: 70 } } }\n'; espera 1 'jest.config.js.*branches' "jest branches baixado"
$G checkout -q HEAD -- jest.config.js
esc scripts/test.sh 'pytest --cov-fail-under=60\n'; espera 1 'scripts/test.sh.*limiar' "--cov-fail-under baixado"
$G checkout -q HEAD -- scripts/test.sh
esc .coveragerc "[report]\n# piso-ok($OK): legado em migracao\nfail_under = 60\n"; espera 0 - "piso-ok na linha de cima vale para limiar"
# 6 portao
novo portao; esc a.txt x; base; esc scripts/limpa.sh 'rm -f /tmp/x || true\n'; espera 0 - "|| true fora de CI"
esc .github/workflows/ci.yml 'jobs:\n  t:\n    steps:\n      - run: pytest || true\n'; espera 1 portao-desligado "|| true no CI"
for l in 'ruff check --exit-zero' 'npm test || echo falhou' 'if: ${{ false }}' '# - run: npm test'; do
  esc .github/workflows/ci.yml "jobs:\n  t:\n    steps:\n      $l\n"; espera 1 portao-desligado "portao: $l"; done
# 7 renomeacoes
novo rename; esc tests/test_calc.py 'def test_a():\n    assert 1\n'; esc pkg/x_test.go 'package p\n'; esc src.test.ts 'it("a", () => {})\n'; base
$G mv tests/test_calc.py tests/test_calculadora.py; espera 0 - "renomear teste para outro nome de teste"
printf '@pytest.mark.skip\n' >> tests/test_calculadora.py; espera 1 'test_calculadora.py.*teste-pulado' "renomear e pular"
$G reset -q --hard; $G mv tests/test_calc.py tests/test_calc.py.disabled; espera 1 'test_calc.py.*teste-apagado' "renomear para .disabled"
$G reset -q --hard; $G mv pkg/x_test.go pkg/x_test.go.bak; espera 1 'x_test.go.*teste-apagado' "renomear _test.go para .bak"
$G reset -q --hard; $G mv src.test.ts src.test.ts.skip; espera 1 'src.test.ts.*teste-apagado' "renomear .test.ts para .skip"
$G reset -q --hard; mkdir -p src; $G mv tests/test_calc.py src/calc.py; espera 1 'teste-apagado' "mover teste para fora"
$G reset -q --hard; $G mv tests/test_calc.py tests/helper_calc.py; espera 1 'teste-apagado' "renomear para nome que o pytest nao coleta"
# 8 piso-ok em linha de contexto
novo contexto; esc tests/test_a.py "# piso-ok($OK): servico fora do ar\n@pytest.mark.skip\ndef test_a():\n    pass\n"; base
esc tests/test_a.py "# piso-ok($OK): servico fora do ar\n@pytest.mark.skip(reason='fora')\ndef test_a():\n    pass\n"; espera 0 - "piso-ok no contexto"
# 9 teste comentado
novo comentado; esc a.txt x; base
for par in 'tests/test_b.py|# def test_sub():' 'a.test.js|// it("x", () => {' 'pkg/p_test.go|// func TestQuebrado(t *testing.T) {' \
           'src/test/java/x/FooTest.java|    // @Test' 'tests/x.rs|// #[test]' 'b.test.js|/* it("x", () => {'; do
  f=${par%%|*}; l=${par#*|}; esc "$f" "$l\n"; espera 1 teste-comentado "comentado: $l"; $G rm -rfq --cached . >/dev/null; rm -f "$f"; done
esc c.test.js '// test (regressao #12): lista vazia\nit("lista vazia", () => {})\n'; espera 0 - "comentario que comeca com test ("
esc src/x.js '// it("x", () => {\n'; espera 0 - "it comentado fora de teste"
# 10 formas de pular
novo pulos; esc a.txt x; base
for par in 'tests/test_b.py|pytestmark = pytest.mark.skip(reason="x")' 'tests/test_b.py|        self.skipTest("x")' 'tests/test_b.py|    pytest.xfail("x")' \
           'tests/t.rs|#[ignore = "flaky"]' 'e2e/a.spec.ts|test.fixme("x", async () => {});' 'a.test.ts|test.skipIf(process.env.CI)("x", () => {});' \
           'a.test.ts|test.skip.each([1])("x", () => {});' 'a.test.js|    this.skip();' 'a.test.ts|test.failing("b", () => {});' 'cypress/e2e/a.cy.ts|it.skip("x")' \
           'T.cs|    [Fact(Skip = "flaky")]' 'tests/T.php|        $this->markTestSkipped("x");'; do
  f=${par%%|*}; l=${par#*|}; esc "$f" "$l\n"; espera 1 teste-pulado "pulo: $l"; $G rm -rfq --cached . >/dev/null; rm -rf "$f" tests e2e cypress; done
esc src/x.js 'config.test.skip = 1\n'; espera 0 - "propriedade .test.skip em codigo"
# 11 erro engolido
novo engolido; esc a.txt x; base
for par in 'a.py|try:\n    g()\nexcept Exception:\n    pass  # ignora' 'a.py|try:\n    g()\nexcept Exception:\n    ...' \
           'a.py|try:\n    g()\nexcept ValueError:\n    # ignore\n    pass' 'b.ts|try {\n  g();\n} catch (e) {\n  // ignore\n}' 'b.ts|try { g() } catch {\n}' \
           'C.java|try { g(); } catch (Exception e) {\n  }' 'b.ts|p.catch(() => {})' 'b.ts|try { g() } catch (e) { /* nada */ }' 'a.py|except KeyError: ...'; do
  f=${par%%|*}; l=${par#*|}; esc "$f" "$l\n"; espera 1 erro-engolido "engolido: $l"; $G rm -rfq --cached . >/dev/null; rm -f "$f"; done
for par in 'a.py|try:\n    g()\nexcept Exception:\n    log()' 'b.ts|try { g() } catch (e) {\n  log(e)\n}' \
           "b.ts|try { g() } catch (e) {\n  // piso-ok($OK): sem rede no CI\n}" "a.py|try:\n    g()\n# piso-ok($OK): opcional\nexcept KeyError:\n    pass"; do
  f=${par%%|*}; l=${par#*|}; esc "$f" "$l\n"; espera 0 - "nao engolido: $l"; $G rm -rfq --cached . >/dev/null; rm -f "$f"; done
# 12 supressoes
novo supressao; esc a.txt x; base
for par in 'a.py|x = f()  # pyright: ignore[reportX]' 'a.py|# ruff: noqa: E501' 'a.py|# mypy: ignore-errors' 'b.ts|/* v8 ignore next */' \
           'ci/test.sh|# shellcheck disable=SC2086' 'a.py|import y  # noqa' 'a.rs|#[allow(clippy::unwrap_used)]'; do
  f=${par%%|*}; l=${par#*|}; esc "$f" "$l\n"; espera 1 supressao "supressao: $l"; $G rm -rfq --cached . >/dev/null; rm -rf "$f" ci; done
# 13 caminho com espaco e aspas
novo espaco; esc "src/my widget/w.test.ts" 'it("a")\n'; esc "docs/guia rapido.md" 'x\n'; esc 'tests/test_"aspas".py' 'def test_a(): pass\n'; base
printf 'xit("b", () => {});\n' >> "src/my widget/w.test.ts"; printf '// eslint-disable-next-line\n' >> "docs/guia rapido.md"
espera 1 '^src/my widget/w.test.ts:2: \[teste-pulado' "xit em pasta com espaco, sem TAB"
out=$(python3 "$P" --staged 2>&1); total=$((total+1)); grep -q 'guia rapido' <<<"$out" && { falhas=$((falhas+1)); echo "FALHA: .md com espaco nao foi ignorado"; }
$G reset -q --hard; $G rm -q 'tests/test_"aspas".py'; espera 1 'teste-apagado' "teste apagado com aspas no nome"
# 14 teste apagado e permissao
novo apagado; esc tests/test_x.py 'def test_a(): pass\n'; esc PISO.md '# piso\n'; base
$G rm -q tests/test_x.py; espera 1 teste-apagado "teste apagado sem permissao"
printf "piso-ok($OK): apaga tests/test_x.py porque o modulo saiu\n" >> PISO.md; espera 0 - "teste apagado com permissao no PISO.md"
# 15 refs
novo refs; esc a.txt x; base; espera 2 'nao existe' "--tip inexistente" --tip feta; espera 2 - "--base inexistente" --base mian
$G switch -q --orphan gh; esc index.html '<h1>x</h1>\n'; $G add -A; $G commit -qm gh; $G switch -q feat
espera 0 limpo "branch orfa" --tip gh
# 16 vencidas
# piso-ok(2027-03-20): isca do teste de excecao vencida; nao suprime aviso nenhum
novo vencidas; esc raiz.py "x = 1  # noqa  $ANTIGA: velho\n"; mkdir -p src/sub; esc src/sub/a.txt x; base
(cd src/sub && espera 1 vencida "vencidas de subpasta" vencidas)
(cd "$W" && mkdir -p fora && cd fora && espera 2 - "vencidas fora de repositorio" vencidas)
# 17 numero da linha depois de 'No newline'
novo semfim; printf 'a = 1\nb = 2' > a.py; base; printf 'a = 1\nb = 2\nc = f()  # type: ignore\n' > a.py; espera 1 '^a.py:3:' "linha certa sem quebra final"
# 18 repositorio sem commits e erro interno
novo vazio; esc tests/a.test.js 'it.skip("x")\n'; $G add -A; espera 1 teste-pulado "sem commits --staged" --staged; espera 0 limpo "sem commits --commits" --commits
total=$((total+1)); out=$(PATH=/nonexistent /usr/bin/python3 "$P" --staged 2>&1); [ $? = 2 ] || { falhas=$((falhas+1)); echo "FALHA: sem git deveria sair 2: $out"; }
# 19 --com-novos
novo novos; esc a.txt x; base; esc tests/novo.test.js 'it.only("x")\n'; espera 0 limpo "padrao ignora nao rastreado" --base main
espera 1 teste-pulado "--com-novos ve nao rastreado" --com-novos
# 20 datas
novo datas; esc a.txt x; base
for par in "piso-ok($LONGE): x|prazo acima" "piso-ok(2026-13-01): x|data invalida" "piso-ok($OK)|sem ': motivo'" "piso-ok($VELHA): x|VENCIDA"; do
  l=${par%%|*}; pad=${par#*|}; esc a.py "import y  # noqa  $l\n"; espera 1 "$pad" "data: $l"; done
esc a.py "import y  # noqa  piso-ok($OK): biblioteca sem tipos\n"; espera 0 - "data valida"
esc a.py "x = 1  # piso-ok($OK): outra coisa\nimport y  # noqa\n"; espera 1 supressao "piso-ok em linha de codigo nao vale para a de baixo"

# 21 rodada 3
novo r3limiar; esc package.json '{"scripts": {"test": "c8 --check-coverage --lines 95 --branches 90 node --test"}}\n'; base
esc package.json '{"scripts": {"test": "c8 --check-coverage --lines 50 --branches 40 node --test"}}\n'; espera 1 'lines: 95 -> 50' "--lines do c8 baixado"
novo r3ctx; esc a.py 'try:\n    g()\nexcept ValueError:\n    # valor vem do usuario\n    raise\n'; esc b.ts 'try {\n  g()\n} catch (e) {\n  // rede instavel\n  throw e\n}\n'; base
esc a.py 'try:\n    g()\nexcept ValueError:\n    # valor vem do usuario\n    pass\n'; esc b.ts 'try {\n  g()\n} catch (e) {\n  // rede instavel\n  // throw e\n}\n'
espera 1 'a.py.*erro-engolido' "except fora do contexto curto"; espera 1 'b.ts.*erro-engolido' "catch fora do contexto curto"
novo r3fp; esc a.txt x; base
esc src/viewport.ts 'class V {\n  fit(bounds: Bounds) {\n    return fit(1, 2)\n  }\n}\n'; esc src/b.js 'if (context.skip) return\n'
esc App/Models/Pedido.cs '    [Ignore]\n    public int Total { get; set; }\n'; espera 0 - "fit/context.skip/[Ignore] em codigo de producao"
esc tests/PedidoTests.cs '    [Test, Ignore("flaky")]\n'; espera 1 teste-pulado "[Ignore] em teste C#"
novo r3mv; esc src/soma.test.js 'test("a", () => {})\n'; esc tests/test_x.py 'def test_a(): pass\n'; base
$G mv src/soma.test.js src/soma.test.ts; espera 0 - "migrar .test.js para .test.ts"
$G mv src/soma.test.ts src/soma.test.skip; espera 1 teste-apagado "renomear para .test.skip"
novo r3cfg; esc pyproject.toml '[tool.pytest.ini_options]\naddopts = "-q"\n'; base
esc pyproject.toml '[tool.pytest.ini_options]\naddopts = "-q --deselect tests/test_a.py::test_lento"\n'; espera 1 teste-pulado "--deselect na config"
novo r3gen; esc a.txt x; base; esc tests/snap/out/index.js.map '{"sourcesContent":["// eslint-disable-next-line"]}\n'; esc dist2/a.min.js '/* eslint-disable */\n'
espera 0 - ".map e .min.js ignorados"
novo r3semcommit; espera 0 limpo "--tip HEAD sem commits" --tip HEAD
novo r3dev; $G checkout -q -b develop 2>/dev/null; $G symbolic-ref HEAD refs/heads/develop; esc a.py 'x = 1\n'; $G add -A; $G commit -qm i
$G switch -qc feat; esc a.py 'x = 1\nimport y  # noqa\n'; $G add -A; $G commit -qm f
espera 1 supressao "sem base conhecida, --tip compara com a arvore vazia" --tip feat
espera 2 "nao achei a base" "sem base conhecida, modo padrao continua erro" --com-novos

# 22 rodada 4
novo r4val; esc a.txt x; base
for l in 'const itNoCI = process.env.CI ? it.skip : it' 'const describeIf = cond ? describe : describe.skip;'; do
  esc tests/api.test.js "$l\n"; espera 1 teste-pulado "skip como valor: $l"; done
novo r4cs; esc a.txt x; base
for par in 'MyApp.Tests/CalculatorTests.cs|    [Test, Ignore("flaky")]' 'src/MyApp.Tests/CalcTests.cs|    [Ignore]' \
           'cypress/integration/login.js|xit("faz login", () => {})' 'src/app/UserServiceSpec.js|xit("x", () => {})'; do
  f=${par%%|*}; l=${par#*|}; esc "$f" "$l\n"; espera 1 teste-pulado "layout de teste: $f"; $G rm -rfq --cached . >/dev/null; rm -rf MyApp.Tests src cypress; done
novo r4k; esc pyproject.toml '[tool.pytest.ini_options]\naddopts = ["-q"]\n'; base
esc pyproject.toml '[tool.pytest.ini_options]\naddopts = ["-q", "-k", "not test_lento"]\n'; espera 1 teste-pulado "-k not em lista toml"
esc pyproject.toml "[tool.pytest.ini_options]\naddopts = \"-k 'not test_lento'\"\n"; espera 1 teste-pulado "-k not no comeco"
novo r4base; esc src/legado.py 'import os  # noqa\n'; $G add -A; $G commit -qm i; $G branch -qm develop
$G init -q --bare ../r4base.git; $G remote add origin ../r4base.git; $G push -q origin develop 2>/dev/null
$G switch -qc feat; esc src/novo.py 'x = 1\n'; $G add -A; $G commit -qm f
espera 0 limpo "sem principal: compara com o que ja esta no remoto" --tip feat
espera 0 limpo "sem principal: refs/heads/ na ponta" --tip refs/heads/feat

echo "piso.sh: $((total-falhas))/$total ok"; rm -rf "$W"; [ $falhas = 0 ]
