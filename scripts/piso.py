#!/usr/bin/env python3
"""Piso: acusa mudancas que baixam a barra de qualidade em vez de resolver o problema.

  piso.py                 compara o trabalho atual (arquivos rastreados) com a base
  piso.py --com-novos     idem, incluindo arquivos novos ainda nao adicionados
  piso.py --base REF      usa outra base (padrao: $PISO_BASE, origin/$GITHUB_BASE_REF, origin/HEAD, main, master, trunk)
  piso.py --staged        olha so o que esta no stage (para pre-commit)
  piso.py --commits       so o que ja foi commitado desde a base (para pre-push)
  piso.py --tip REF       como --commits, mas olhando REF em vez de HEAD
  piso.py vencidas        lista excecoes "piso-ok" vencidas ou mal escritas no repositorio todo

O que acusa, so em linhas ADICIONADAS ou arquivos APAGADOS pela mudanca:
  teste-pulado, teste-comentado, teste-apagado, supressao, portao-desligado, limiar-baixado, erro-engolido

Excecao legitima: na mesma linha, ou numa linha so de comentario logo acima, escreva
  piso-ok(AAAA-MM-DD): motivo
A data e o vencimento, no maximo 90 dias a frente. Vencida, volta a acusar.
Para apagar um arquivo de teste de proposito, acrescente em qualquer arquivo da mudanca
(por exemplo PISO.md) a linha:  piso-ok(AAAA-MM-DD): apaga <caminho do teste> porque <motivo>

Saida: 0 limpo, 1 achados, 2 erro de uso, de git ou interno. Sem dependencias alem de git e Python 3.8+.
"""
import os, re, shutil, subprocess, sys, tempfile
from datetime import date, timedelta

HOJE = date.today()
LIMITE = HOJE + timedelta(days=90)
ARVORE_VAZIA = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"

OK = re.compile(r"piso-ok\(([^)]*)\)(:\s*\S)?")
SO_COMENTARIO = re.compile(r"\s*(#|//|--\s|<!--|/\*|\*\s|\*$)")

IGNORAR = re.compile(r"(\.md|\.mdx|\.lock|-lock\.json|\.snap|\.svg|\.map|\.min\.(js|css))$|(^|/)piso\.py$|(^|/)(node_modules|vendor|dist|build)/")
EH_TESTE = re.compile(r"(^|/)(tests?|__tests__|specs?|integration_test|cypress)/|(^|/)[^/]+\.Tests?/|[._-](test|spec|cy)\.[a-z]+$"
                      r"|(^|/)test_[^/]+\.py$|_test\.go$|(Tests?|IT|Spec)\.(java|kt|scala|cs|swift|groovy)$|[a-z]Spec\.[cm]?[jt]sx?$")
# nome que o executor de testes coleta (pasta de testes sozinha nao basta)
CODIGO = r"([cm]?[jt]sx?|[cm]?ts|py|go|rb|java|kts?|scala|cs|swift|groovy|php|rs|dart|exs?|c|cc|cpp|hpp|h|m|mm|lua|vue|svelte|coffee|fs)"
NOME_TESTE = re.compile(r"[._-](test|spec|cy)\." + CODIGO + r"$|(^|/)test_[^/]+\.py$|_test\.(go|py|rb|exs?)$"
                        r"|(Tests?|IT|Spec)\.(java|kt|scala|cs|swift|groovy)$")


class TesteXit:
    """Arquivo de teste de executor que usa xit/fit/xdescribe (Jasmine, Jest, Mocha, RSpec)."""
    EXT = re.compile(r"\.([cm]?[jt]sx?|rb|coffee)$")

    def search(self, caminho):
        return EH_TESTE.search(caminho) and self.EXT.search(caminho)


EH_TESTE_XIT = TesteXit()
EH_PORTAO = re.compile(
    r"(^|/)\.github/|(^|/)\.gitlab-ci|(^|/)\.circleci/|(^|/)\.husky/|(^|/)verificar[^/]*$|(^|/)Makefile$|(^|/)justfile$"
    r"|(^|/)package\.json$|(^|/)lefthook|(^|/)\.pre-commit|(^|/)Jenkinsfile$|(^|/)azure-pipelines|(^|/)bitbucket-pipelines"
    r"|(^|/)ci/|(^|/)(ci|tests?|check|lint)[^/]*\.sh$")
EH_CONFIG = re.compile(
    r"(^|/)(jest|vitest|vite|karma|playwright)\.config\.[cm]?[jt]s$|(^|/)karma\.conf\.[jt]s$|(^|/)\.nycrc|(^|/)\.c8rc"
    r"|(^|/)\.?codecov\.ya?ml$|(^|/)pyproject\.toml$|(^|/)setup\.cfg$|(^|/)tox\.ini$|(^|/)pytest\.ini$|(^|/)\.coveragerc$"
    r"|(^|/)sonar-project\.properties$|(^|/)analysis_options\.yaml$")

# (nome, so vale nestes arquivos, padrao)
REGRAS = [
    ("teste-pulado", None, re.compile(
        r"(?<![.\w$])(it|test|describe|context|suite|group|testWidgets)\.(skip|only|todo|fixme|skipIf|failing)\s*[(.]"
        r"|\bpytest\.mark\.(skip|skipif|xfail)\b|@unittest\.(skip|expectedFailure)|\bpytest\.(skip|xfail)\(|\bself\.skipTest\("
        r"|@Skip\(|#\[ignore\b|@Disabled\b|@Ignore\b|\[(Fact|Theory)\([^)]*\bSkip\s*="
        r"|\bXCTSkip\(|markTest(Skipped|Incomplete)\(|@tag\s+:skip\b")),
    ("teste-pulado", EH_TESTE, re.compile(
        r"\bskip:\s*(true|['\"])|\bt\.Skip(f|Now)?\(|\bthis\.skip\(\)|[\[,]\s*Ignore\s*[(\]]"
        r"|(?<![.\w$])(it|test|describe|context|suite|group|testWidgets)\.(skip|only|todo|fixme|skipIf|failing)\b")),
    ("teste-pulado", EH_CONFIG, re.compile(r"--deselect\b|(^|[\s\"'\[,])-k(\s+|[\"']\s*,\s*[\"']|=)['\"]?not\s")),
    ("teste-pulado", EH_TESTE_XIT, re.compile(r"(?<![.\w$])(?<!def )(xit|xdescribe|xtest|xcontext|xspecify|fit|fdescribe|fcontext)(\s*\(|\s+['\"])")),
    ("teste-comentado", EH_TESTE, re.compile(
        r"^\s*(#|//|/\*+|\*)\s*((async\s+)?def\s+test_\w*|(it|test|describe|testWidgets)\s*\(\s*['\"`]"
        r"|func\s+Test\w*\s*\(|@Test\b|#\[(tokio::)?test\]|fn\s+test_\w*)")),
    ("supressao", None, re.compile(
        r"@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|biome-ignore|deno-lint-ignore|#.*\bnoqa\b|#\s*type:\s*ignore"
        r"|pyright:\s*ignore|mypy:\s*ignore-errors|pylint:\s*disable|//\s*ignore(_for_file)?:|//\s*nolint|//\s*lint:ignore"
        r"|#!?\[(allow|expect)\(|@SuppressWarnings|@Suppress\(|shellcheck\s+disable|rubocop:\s*disable|phpcs:\s*(ignore|disable)"
        r"|@phpstan-ignore|stylelint-disable|swiftlint:\s*disable|\bnosec\b|istanbul ignore|c8 ignore|v8 ignore"
        r"|pragma:\s*no cover|coverage:ignore|nosemgrep|NOSONAR")),
    ("portao-desligado", EH_PORTAO, re.compile(
        r"continue-on-error:\s*true|allow_failure:\s*true|\|\|\s*(true|:|exit 0)\s*($|[;#\"')])|\|\|\s*echo\b"
        r"|--no-verify|\bif:\s*(false\b|\$\{\{\s*false\s*\}\})|HUSKY=0|--passWithNoTests|--no-fatal-(infos|warnings)"
        r"|--exit-zero\b|set \+e\b|^\s*#\s*-\s*(run|uses|name):")),
    ("erro-engolido", None, re.compile(
        r"catch\s*(\([^)]*\))?\s*\{\s*(/\*.*?\*/\s*)?\}|except[^:]*:\s*(pass\b|\.\.\.\s*($|#))"
        r"|\.catch\(\s*\(?\s*\w*\s*\)?\s*=>\s*(\{\s*\}|undefined|null)\s*\)|\.catch\(\s*(function\s*\(\s*\w*\s*\)\s*\{\s*\}|noop)\s*\)")),
]
LIMIAR = re.compile(
    r"(\bthreshold|\bfail[_-]?under|\bmin[_-]?coverage|\bcoverage|(?<!\w)(?<!\w-)branches|(?<!\w)(?<!\w-)functions"
    r"|(?<!\w)(?<!\w-)lines|(?<!\w)(?<!\w-)statements)\b[\"']?(?:\s*[:=]\s*|\s+)[\"']?(\d+(?:\.\d+)?)",
    re.I)


class Erro(Exception):
    pass


def git(*a, env=None, ok=(0,)):
    r = subprocess.run(["git", "-c", "core.quotePath=false", *a], capture_output=True, text=True,
                       encoding="utf-8", errors="replace", env=env)
    if r.returncode not in ok:
        raise Erro(f"git {' '.join(a)} falhou: {r.stderr.strip()}")
    return r.stdout


def existe(ref):
    return subprocess.run(["git", "rev-parse", "--verify", "-q", ref], capture_output=True).returncode == 0


def base_padrao(ponta="HEAD", commits=False):
    """A branch principal; no CI de pull request, a base dele. Para --commits/--tip sem principal conhecida,
    o upstream da ponta (o que ainda nao foi enviado), ou None (quem chama procura o que ja esta num remoto)."""
    if os.environ.get("PISO_BASE"):
        return os.environ["PISO_BASE"]
    candidatos = ["origin/" + os.environ["GITHUB_BASE_REF"]] if os.environ.get("GITHUB_BASE_REF") else []
    for ref in candidatos + ["origin/HEAD", "origin/main", "origin/master", "origin/trunk", "main", "master", "trunk"]:
        if existe(ref):
            return ref
    if commits:
        nome = ponta[len("refs/heads/"):] if ponta.startswith("refs/heads/") else ponta
        return f"{nome}@{{upstream}}" if existe(f"{nome}@{{upstream}}") else None
    raise Erro("nao achei a base (origin/HEAD, main, master ou trunk). Rode 'git remote set-head origin -a' "
               "ou defina PISO_BASE")


def excecao(texto):
    """True se ha excecao valida; senao o motivo de nao valer; None se nao ha excecao."""
    m = OK.search(texto)
    if not m:
        return "sem-data" if "piso-ok" in texto else None
    try:
        d = date.fromisoformat(m.group(1))
    except ValueError:
        return "data invalida"
    if not m.group(2):
        return "sem motivo"
    if d < HOJE:
        return "vencida"
    if d > LIMITE:
        return "prazo acima de 90 dias"
    return True


SUFIXO = {"vencida": " (excecao VENCIDA)", "sem-data": " (piso-ok sem data nao vale)",
          "data invalida": " (piso-ok com data invalida)", "sem motivo": " (piso-ok sem ': motivo' nao vale)",
          "prazo acima de 90 dias": " (piso-ok com prazo acima de 90 dias)"}

# abre um catch que termina a linha; o corpo vazio (so comentario) e fechado depois
ABRE_CATCH = re.compile(r"\bcatch\s*(\([^)]*\))?\s*\{\s*(//.*|/\*.*\*/\s*)?$")
CORPO_PASS = re.compile(r"\s*(pass|\.\.\.)\s*(#.*)?$")
EXCEPT = re.compile(r"\s*except\b.*:\s*(#.*)?$")


def vazia_ou_comentario(texto):
    return not texto.strip() or bool(SO_COMENTARIO.match(texto))


DIFF = ["diff", "--no-color", "--no-ext-diff", "--no-textconv", "--src-prefix=a/", "--dst-prefix=b/", "-M"]


def caminho_mais(l):
    """Caminho do cabecalho '+++ b/...' (com ou sem aspas); None para /dev/null."""
    resto = l[4:].rstrip("\t")  # o git poe TAB no fim quando o nome tem espaco
    if resto.startswith('"') and resto.endswith('"'):
        resto = resto[1:-1].encode("utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8", "replace")
    return resto[2:] if resto.startswith("b/") else None


def continua_teste(velho, novo):
    """Renomeacao que mantem o arquivo na suite: o nome novo ainda e de teste (a.test.js -> a.test.ts vale);
    se o velho so contava pela pasta de testes, exige a mesma extensao e ainda numa pasta de testes."""
    if NOME_TESTE.search(velho):
        return bool(NOME_TESTE.search(novo))
    return os.path.splitext(velho)[1] == os.path.splitext(novo)[1] and bool(EH_TESTE.search(novo))


def analisar(args, env=None):
    achados, apagados, permissoes = [], [], []
    renomes = {}
    campos = git(*DIFF, "--name-status", "-z", "--diff-filter=R", *args, env=env).split("\0")
    i = 0
    while i + 2 < len(campos):
        renomes[campos[i + 1]] = campos[i + 2]
        i += 3
    sem_m = [x for x in DIFF if x != "-M"]
    campos = git(*sem_m, "--no-renames", "--name-status", "-z", "--diff-filter=D", *args, env=env).split("\0")
    for caminho in campos[1::2]:
        if not EH_TESTE.search(caminho) or IGNORAR.search(caminho):
            continue
        novo = renomes.get(caminho)
        if novo and continua_teste(caminho, novo):
            continue
        apagados.append(caminho)

    arquivo, n, anterior = None, 0, ""
    removidos, adicionados = {}, {}
    bloco = None   # catch ou except aberto (ver engolido)
    # contexto largo para achar o except/catch acima de uma linha mudada; contexto nao passa pelas regras
    for l in git(*DIFF, "--unified=6", "--diff-filter=AMR", *args, env=env).splitlines():
        if l.startswith("+++ "):
            arquivo = caminho_mais(l)
            anterior, bloco = "", None
            continue
        if l.startswith("--- ") or arquivo is None or l.startswith("\\"):
            continue
        if l.startswith("@@"):
            m = re.search(r"\+(\d+)", l)
            n = int(m.group(1)) - 1 if m else 0
            anterior, bloco = "", None
            continue
        texto = l[1:]
        if l.startswith("+") and excecao(texto) is True:
            permissoes.append(texto)
        if IGNORAR.search(arquivo):
            continue
        config = EH_CONFIG.search(arquivo) or EH_PORTAO.search(arquivo)
        if l.startswith("-"):
            if config:
                for chave, num in LIMIAR.findall(texto):
                    removidos.setdefault((arquivo, chave.lower()), []).append(float(num))
            continue
        n += 1
        bloco, achado = engolido(bloco, anterior, l, n, texto)
        if achado:
            achados.append((arquivo,) + achado)
        if l.startswith(" "):
            anterior = texto
            continue
        if not l.startswith("+"):
            continue
        ex = excecao(texto) or (excecao(anterior) if SO_COMENTARIO.match(anterior) else None)
        if config:
            for chave, num in LIMIAR.findall(texto):
                adicionados.setdefault((arquivo, chave.lower()), []).append((float(num), n, texto, ex))
        vistos = set()
        for nome, onde, padrao in REGRAS:
            if nome in vistos or (onde is not None and not onde.search(arquivo)):
                continue
            if padrao.search(texto):
                vistos.add(nome)
                if ex is True:
                    continue
                achados.append((arquivo, n, nome + SUFIXO.get(ex, ""), texto.strip()[:110]))
        anterior = texto

    for chave, novos in adicionados.items():
        velhos = removidos.get(chave)
        if not velhos:
            continue
        for num, n, texto, ex in novos:
            if num < max(velhos) and ex is not True:
                achados.append((chave[0], n, "limiar-baixado" + SUFIXO.get(ex, ""), f"{chave[1]}: {max(velhos):g} -> {num:g}"))

    for caminho in apagados:
        if not any(caminho in p or os.path.basename(caminho) in p for p in permissoes):
            achados.insert(0, (caminho, 0, "teste-apagado", "arquivo de teste removido"))
    return achados


def engolido(bloco, anterior, l, n, texto):
    """Erro engolido em varias linhas: 'catch (e) {' ... '}' ou 'except X:' ... 'pass', so comentario no meio.
    Devolve (bloco ainda aberto, achado ou None). A excecao piso-ok vale em qualquer linha do bloco
    ou na linha so de comentario logo acima dele."""
    mais = l.startswith("+")
    if bloco is not None:
        tipo, linha, cabeca, textos, tem_mais = bloco
        textos.append(texto)
        tem_mais = tem_mais or mais
        fecha = texto.strip().startswith("}") if tipo == "catch" else bool(CORPO_PASS.match(texto))
        if fecha:
            if not tem_mais:
                return None, None
            estados = [excecao(t) for t in textos]
            if True in estados:
                return None, None
            ruim = next((e for e in estados if e), None)
            onde, trecho = (linha, cabeca) if tipo == "catch" else (n, texto)
            return None, (onde, "erro-engolido" + SUFIXO.get(ruim, ""), trecho.strip()[:110])
        if vazia_ou_comentario(texto):
            return (tipo, linha, cabeca, textos, tem_mais), None
    acima = [anterior] if SO_COMENTARIO.match(anterior) else []
    if ABRE_CATCH.search(texto):
        return ("catch", n, texto, acima + [texto], mais), None
    if EXCEPT.match(texto):
        return ("except", n, texto, acima + [texto], mais), None
    return None, None


def com_novos():
    """Ambiente com um indice temporario onde os arquivos novos aparecem como intencao de adicionar."""
    pasta = tempfile.mkdtemp(prefix="piso-")
    indice = os.path.join(pasta, "index")
    atual = git("rev-parse", "--git-path", "index").strip()
    if os.path.exists(atual):
        shutil.copyfile(atual, indice)
    env = dict(os.environ, GIT_INDEX_FILE=indice)
    git("add", "--intent-to-add", "--all", env=env)
    return env, pasta


def vencidas():
    topo = git("rev-parse", "--show-toplevel").strip()
    r = subprocess.run(["git", "-c", "core.quotePath=false", "grep", "-nI", "--untracked", "piso-ok", "--", ".",
                        ":!*.md", ":!*piso.py"], capture_output=True, text=True, encoding="utf-8", errors="replace",
                       cwd=topo)
    if r.returncode not in (0, 1):
        raise Erro(f"git grep falhou: {r.stderr.strip()}")
    ruins = []
    for l in r.stdout.splitlines():
        estado = excecao(l)
        if estado is not True:
            ruins.append(f"{l.strip()[:140]}   <- {estado}")
    print("\n".join(ruins) if ruins else "piso: nenhuma excecao vencida")
    return 1 if ruins else 0


def principal(a):
    if a[:1] == ["vencidas"]:
        return vencidas()
    if a[:1] in (["-h"], ["--help"]):
        print(__doc__)
        return 0
    staged = commits = novos = False
    base = tip = None
    i = 0
    while i < len(a):
        if a[i] == "--staged":
            staged = True
        elif a[i] == "--commits":
            commits = True
        elif a[i] == "--com-novos":
            novos = True
        elif a[i] in ("--base", "--tip") and i + 1 < len(a):
            if a[i] == "--base":
                base = a[i + 1]
            else:
                tip, commits = a[i + 1], True
            i += 1
        else:
            print(__doc__, file=sys.stderr)
            return 2
        i += 1
    if staged and (commits or base or novos):
        print("piso: --staged nao combina com --base, --commits, --tip nem --com-novos", file=sys.stderr)
        return 2
    if commits and novos:
        print("piso: --com-novos nao combina com --commits nem --tip", file=sys.stderr)
        return 2

    env, pasta = (com_novos() if novos else (None, None))
    try:
        ponta = tip or "HEAD"
        if tip and tip != "HEAD" and not existe(tip):
            raise Erro(f"--tip {tip}: essa referencia nao existe")
        if staged:
            args = ["--cached"]
        elif not existe(ponta):
            if commits:
                print("piso: limpo")
                return 0
            args = [ARVORE_VAZIA]
        else:
            ref = base or base_padrao(ponta, commits)
            if ref is not None and not existe(ref):
                raise Erro(f"a base {ref} nao existe")
            if ref:
                mb = git("merge-base", ref, ponta, ok=(0, 1)).strip()
            else:  # sem principal nem upstream: o ancestral mais novo que ja esta em algum remoto
                remotos = git("for-each-ref", "--format=%(objectname)", "refs/remotes").split()
                mb = git("merge-base", ponta, *remotos, ok=(0, 1)).strip() if remotos else ""
            mb = mb or ARVORE_VAZIA  # branch orfa ou repositorio sem remoto: tudo o que a ponta tem e novo
            args = [mb, ponta] if commits else [mb]
        achados = analisar(args, env)
    finally:
        if pasta:
            shutil.rmtree(pasta, ignore_errors=True)

    if not achados:
        print("piso: limpo")
        return 0
    for arq, n, nome, trecho in achados:
        print(f"{arq}:{n}: [{nome}] {trecho}")
    print(f"\npiso: {len(achados)} mudanca(s) baixam a barra. Resolva a causa, ou registre a excecao com\n"
          "      piso-ok(AAAA-MM-DD): motivo   (a data e o vencimento, ate 90 dias) e avise o dono.")
    if any(a[2] == "teste-apagado" for a in achados):
        print("      Teste apagado de proposito: acrescente em PISO.md a linha\n"
              "      piso-ok(AAAA-MM-DD): apaga <caminho> porque <motivo>")
    return 1


if __name__ == "__main__":
    try:
        sys.exit(principal(sys.argv[1:]))
    except Erro as e:
        print(f"piso: {e}", file=sys.stderr)
        sys.exit(2)
    except Exception as e:  # erro interno nunca pode parecer "achado"
        print(f"piso: erro interno ({type(e).__name__}: {e})", file=sys.stderr)
        sys.exit(2)
