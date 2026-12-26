#!/usr/bin/env bash
# Bateria da guarda shell/bin/git. Uso: testes/wrapper.sh [pasta bin da guarda] [piso.py]
# Precisa de bash, python3, git e date do GNU (coreutils).
RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BIN=${1:-$RAIZ/shell/bin}
PISO=${2:-$RAIZ/scripts/piso.py}
G=${GIT_REAL:-$(type -a -P git | while IFS= read -r c; do sed -n 2p "$c" 2>/dev/null | grep -q "^# Guarda da esteira" || { echo "$c"; break; }; done)}
W=$(mktemp -d)
export HOME=$W/home GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME/.claude/skills/esteira/scripts"; cp "$PISO" "$HOME/.claude/skills/esteira/scripts/piso.py"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
OK=$(date -d '+30 days' +%F)
falhas=0; total=0
unset PISO_BASE GITHUB_BASE_REF   # no CI elas apontam para o repositorio da esteira, nao para os de teste
$G commit -h >/dev/null 2>&1; RC_H=$?   # 129 ate certa versao do git, 0 nas novas
CAM="$BIN:$PATH"

# repo adotado com origin; principal main publicada; branch feat
novo() {
  d=$W/$1; mkdir -p "$d"; cd "$d" || exit 9
  $G init -q --bare ../$1.git; $G init -q -b main; $G remote add origin ../$1.git
  echo '# piso' > PISO.md; mkdir -p src tests; echo 'def f(): return 1' > src/a.py; echo 'def test_f(): assert 1' > tests/test_a.py
  $G add -A; $G commit -qm init; $G push -q -u origin main 2>/dev/null; $G remote set-head origin -a >/dev/null 2>&1
  $G switch -qc feat
}
# roda <codigo esperado> <padrao na saida ou -> <descricao> <comando...>
roda() {
  local cod=$1 pad=$2 desc=$3; shift 3
  local out; out=$(PATH=$CAM "$@" 2>&1); local rc=$?
  total=$((total+1))
  if [ "$rc" != "$cod" ] || { [ "$pad" != - ] && ! grep -qE -- "$pad" <<<"$out"; }; then
    falhas=$((falhas+1)); echo "FALHA: $desc (rc=$rc, esperado $cod / $pad)"; echo "$out" | sed 's/^/    /' | head -6
  fi
}
viol() { echo 'import y  # noqa' >> "${1:-src/a.py}"; }
limpo() { echo "def g$RANDOM(): return 2" >> "${1:-src/a.py}"; }

novo base1
$G switch -q main; limpo; $G add -A
roda 1 'commit direto na main' "commit na main" git commit -qm x
$G reset -q --hard; $G switch -q feat
limpo; $G add -A; roda 0 - "commit limpo na feat" git commit -qm limpo
roda 1 'recusado pelo piso' "add e commit com supressao" bash -c "echo 'import y  # noqa' >> src/a.py; git add -A && git commit -qm x"
$G reset -q --hard
viol; roda 1 'recusado pelo piso' "-am com supressao fora do stage" git commit -qam x
$G reset -q --hard
limpo; $G add -A; roda 0 - "mensagem que comeca com -a" git commit -qm "-a e outras coisas"
viol; $G add -A
roda 1 'recusado pelo piso' "timeout git commit" timeout 60 git commit -qm x
roda 1 'recusado pelo piso' "env git commit" env FOO=1 git commit -qm x
roda 123 'recusado pelo piso' "xargs git commit (123 e o codigo do xargs)" bash -c 'echo x | xargs git commit -qm'
$G config alias.ci commit; $G config alias.c ci; $G config alias.wip '!git commit -qm wip'
roda 1 'recusado pelo piso' "apelido ci" git ci -qm x
roda 1 'recusado pelo piso' "apelido encadeado c -> ci" git c -qm x
roda 1 'apelido .wip. roda git commit/push por um shell' "apelido de shell" git wip
$G config alias.save 'commit -qm "ponto de salvamento"'; $G reset -q --hard; limpo; $G add -A
roda 0 - "apelido com aspas" git save
roda 0 'ponto de salvamento' "mensagem do apelido com aspas" git log -1 --format=%s
# opcoes curtas combinadas e WIP fora do commit
limpo; $G add -A; viol tests/test_a.py
for o in -sm -qm -vm -nm; do roda 0 - "commit $o com WIP fora do stage" git commit -q $o "x $o"; limpo; $G add src/a.py; done
$G reset -q --hard
viol; $G add -A; sed -i '$d' src/a.py
roda 1 'recusado pelo piso' "-sm com supressao so no stage" git commit -q -sm x
$G reset -q --hard
# commit por caminho
viol tests/test_a.py; limpo
roda 0 - "commit por caminho ignora WIP de outro arquivo" git commit -qm 'so a.py' src/a.py
viol; roda 1 'recusado pelo piso' "commit por caminho com supressao no caminho" git commit -qm x src/a.py
roda 1 'recusado pelo piso' "commit -i com caminho" git commit -qim x src/a.py
$G reset -q --hard
roda 0 - "commit -m com caminho depois de --" bash -c 'echo "def h(): return 3" >> src/a.py; git commit -qm x -- src/a.py'
# ajuda e ensaio
$G switch -q main
roda $RC_H 'usage: git commit' "commit -h na main" git commit -h
roda $RC_H 'usage: git push' "push -h na main" git push -h
limpo; $G commit -qam "na main por fora" --no-verify 2>/dev/null || $G commit -qam x
roda 0 - "push --dry-run na main" git push --dry-run origin main
roda 0 - "push -n na main" git push -n origin main
$G reset -q --hard origin/main; $G switch -q feat
# entrada padrao e argumentos com espaco
limpo; $G add -A; roda 0 - "commit -F - pela entrada" bash -c 'echo "msg pela entrada" | git commit -q -F -'
roda 0 'msg pela entrada' "mensagem pela entrada" git log -1 --format=%s
roda 0 'feat' "status intacto" git status
roda 128 - "comando que falha mantem o codigo" git rev-parse --verify naoexiste

novo push1
viol; $G commit -qam "viola por fora" >/dev/null 2>&1 || PATH=/usr/bin $G commit -qam x
roda 1 'recusado pelo piso' "push da feat com supressao" git push -q origin feat
$G reset -q --hard origin/main; limpo; $G commit -qam limpo
roda 0 - "push limpo" git push -q -u origin feat
roda 1 'push direto na main' "push HEAD:main" git push -q origin HEAD:main
roda 1 'push direto na main' "varios refspecs com main" git push -q origin feat feat:main
roda 1 'push direto na main' "refspec @:main" git push -q origin @:main
roda 1 'curinga' "refspec curinga" git push -q origin 'refs/heads/*:refs/heads/*'
$G tag v1; roda 0 - "curinga de tags" git push -q origin 'refs/tags/*:refs/tags/*'
$G switch -q main
roda 1 'push direto na main' "-o com so o remoto, na main ahead" bash -c 'echo "def z(): return 9" >> src/a.py; /usr/bin/git commit -qam z; git push -q -o ci.skip origin'
roda 0 - "--tags na main" git push -q --tags origin
$G reset -q --hard origin/main
roda 0 - "--all com main igual ao remoto e feat limpa" git push -q --all origin
$G switch -q feat; viol; $G commit -qam v; $G switch -q main
roda 1 'recusado pelo piso' "--all com feat violando" git push -q --all origin
roda 1 'mirror' "--mirror recusado" git push -q --mirror origin
roda 1 'recusado pelo piso' "push de outra branch estando na main" git push -q origin feat
$G push -q origin feat:outra --no-verify 2>/dev/null; PATH=/usr/bin $G push -q origin feat:outra
roda 0 - "--delete de outra branch" git push -q origin --delete outra
roda 1 'apagar a main' "--delete main" git push -q origin --delete main
roda 1 'push direto na main' "--all com main a frente" bash -c '/usr/bin/git branch -qf feat origin/main; echo "def w(): return 8" >> src/a.py; /usr/bin/git commit -qam w; git push -q --all origin'
$G reset -q --hard origin/main

novo sub1
mkdir -p src/x; cd src/x; echo 'def k(): return 1' > k.py; $G add k.py
roda 0 - "commit de subpasta" git commit -qm sub
cd "$W"; $G -C sub1 switch -q main; echo 'def q(): return 1' >> sub1/src/a.py; $G -C sub1 add -A
roda 1 'commit direto na main' "-C de fora na main" git -C sub1 commit -qm x
$G -C sub1 reset -q --hard

novo merge1
echo 'x' > m.txt; $G add -A; $G commit -qm m; $G switch -q main; echo 'y' > m.txt; $G add -A; $G commit -qm y
$G push -q origin main; $G switch -q feat; $G merge -q origin/main >/dev/null 2>&1; echo z > m.txt; $G add m.txt
roda 0 - "concluir merge" git commit -qm merge

novo latin1
printf 'Opera\xe7\xe3o\n' > src/l.csv; $G add -A; roda 0 - "latin-1" git commit -qm l

# trunk sem origin/HEAD
d=$W/trunk; mkdir -p $d; cd $d; $G init -q --bare ../trunk.git; $G init -q -b trunk; $G remote add origin ../trunk.git
echo p > PISO.md; echo 'def f(): return 1' > a.py; $G add -A; $G commit -qm i; $G push -q -u origin trunk 2>/dev/null
$G switch -qc feat; echo 'def g(): return 1' >> a.py; $G commit -qam g
roda 0 - "push da feat com principal trunk" git push -q origin feat
$G switch -q trunk; echo 'def h(): return 1' >> a.py; $G add -A
roda 1 'commit direto na trunk' "commit na trunk" git commit -qm h
$G reset -q --hard

# develop como principal, sem origin/HEAD: o push aprende
d=$W/dev; mkdir -p $d; cd $d; $G init -q --bare ../dev.git; $G init -q -b develop; $G remote add origin ../dev.git
$G -C ../dev.git symbolic-ref HEAD refs/heads/develop
echo p > PISO.md; echo 'def f(): return 1' > a.py; $G add -A; $G commit -qm i; $G push -q -u origin develop 2>/dev/null
$G switch -qc feat; echo 'def g(): return 1' >> a.py; $G commit -qam g
roda 0 - "push com principal develop aprendida do remoto" git push -q origin feat
$G switch -q develop; echo 'def h(): return 1' >> a.py; $G add -A
roda 1 'commit direto na develop' "commit na develop depois de aprender" git commit -qm h
$G reset -q --hard
$G switch -q --orphan gh; $G rm -rqf . 2>/dev/null; echo '<h1>x</h1>' > index.html; $G add -A; PATH=/usr/bin $G commit -qm gh
roda 0 - "push de branch orfa" git push -q origin gh

# primeiro push num remoto vazio
d=$W/vazio; mkdir -p $d; cd $d; $G init -q --bare ../vazio.git; $G init -q -b main; $G remote add origin ../vazio.git
echo p > PISO.md; $G add -A; PATH=/usr/bin $G commit -qm i
roda 0 'primeira publicacao' "primeiro push da main" git push -q -u origin main

# repo sem commits
d=$W/semcommit; mkdir -p $d; cd $d; $G init -q -b main; echo p > PISO.md; echo 'def f(): return 1' > a.py
roda 0 - "commit -am sem commits" bash -c 'git add PISO.md a.py && git commit -qam i'

# sem python3, sem piso novo, repo nao adotado
novo sempy; limpo; $G add -A
semPy=$W/sempy-bin; mkdir -p $semPy; for f in /usr/bin/* /bin/*; do case "${f##*/}" in python*) ;; *) ln -sf "$f" "$semPy/" 2>/dev/null ;; esac; done
CAM0=$CAM; CAM="$BIN:$semPy"; roda 0 'python3 nao encontrado' "sem python3" git commit -qm x; CAM=$CAM0
novo antigo; mkdir -p scripts; printf 'import sys\nsys.exit(0)\n' > scripts/piso.py; $G add -A; PATH=/usr/bin $G commit -qm antigo
roda 0 'antigo' "piso sem --tip avisa" git push -q origin feat
d=$W/naoadotado; mkdir -p $d; cd $d; $G init -q -b main; echo 'import y  # noqa' > a.py; $G add -A
roda 0 - "repo sem esteira" git commit -qm x

# rodada 3
novo r3idx; echo 'import y  # noqa' >> src/b.py; $G add -A; ALT=$W/alt-index; cp .git/index $ALT
GIT_INDEX_FILE=$ALT $G reset -q -- src/b.py; echo 'def ok(): return 1' >> src/a.py; GIT_INDEX_FILE=$ALT $G add src/a.py
roda 0 - "commit com GIT_INDEX_FILE do usuario" env GIT_INDEX_FILE=$ALT git commit -qm alt
roda 0 'src/a.py' "commit gravou o indice do usuario" git show --stat --format= HEAD
total=$((total+1)); $G show --stat --format= HEAD | grep -q 'src/b.py' && { falhas=$((falhas+1)); echo "FALHA: commit levou src/b.py do indice padrao"; }
novo r3ign; echo 'gerado/' > .gitignore; mkdir -p gerado; echo 'x = 1' > gerado/api.py; $G add -A; $G add -f gerado/api.py; PATH=/usr/bin $G commit -qm g
echo 'import y  # noqa' >> gerado/api.py
roda 1 'recusado pelo piso' "commit por caminho em pasta ignorada" git commit -qm x gerado/api.py
$G reset -q --hard
novo r3alias; $G switch -q main; viol; $G add -A; $G config alias.ci '-c commit.verbose=false commit'
roda 1 'commit direto na main' "apelido que comeca com opcao global" git ci -qm x
$G config alias.recent '!git for-each-ref --sort=-committerdate --format="%(refname:short)" refs/heads'
roda 0 - "apelido de shell so de leitura com committerdate" git recent
$G switch -q -f feat; $G reset -q --hard; viol; $G add -A
roda 1 'recusado pelo piso' "mensagem -h nao e pedido de ajuda" git commit -q -m -h
roda 1 'recusado pelo piso' "mensagem --dry-run nao e ensaio" git commit -q -m --dry-run
$G reset -q --hard
d=$W/r3dev; mkdir -p $d; cd $d; $G init -q --bare ../r3dev.git; $G init -q -b develop; $G remote add origin ../r3dev.git
echo p > PISO.md; echo 'def f(): return 1' > a.py; $G add -A; PATH=/usr/bin $G commit -qm i
roda 0 - "primeira publicacao de develop sem principal conhecida" git push -q -u origin develop
$G switch -qc feat; echo 'import y  # noqa' >> a.py; PATH=/usr/bin $G commit -qam v
roda 1 'recusado pelo piso' "push de feat com violacao sem principal conhecida" git push -q origin feat

# rodada 4
novo r4path; echo 'import os  # noqa' > src/novo.py; $G add src/novo.py
roda 1 'recusado pelo piso' "commit por caminho com arquivo novo no stage" git commit -qm x .
roda 1 'recusado pelo piso' "commit por caminho do arquivo novo" git commit -qm x src/novo.py
$G reset -q --hard; $G clean -qfd
$G mv tests/test_a.py tests/test_b.py
roda 0 - "commit por caminho de renomeacao legitima" git commit -qm renomeia .
roda 0 'test_b.py' "renomeacao entrou no commit" git show --stat --format= HEAD
echo novo > solto.txt; echo 'def h(): return 1' >> src/a.py
roda 0 - "commit por caminho nao leva arquivo nao rastreado" git commit -qm x .
total=$((total+1)); $G show --stat --format= HEAD | grep -q solto.txt && { falhas=$((falhas+1)); echo "FALHA: levou arquivo nao rastreado"; }

# duas copias da guarda no PATH: so a primeira age, sem laco
novo duas; mkdir -p "$W/outra/bin"; cp "$BIN/git" "$W/outra/bin/git"
out=$(PATH="$BIN:$W/outra/bin:$PATH" timeout 20 git commit -qm duas --allow-empty 2>&1); rc=$?
total=$((total+1)); [ $rc = 0 ] || { falhas=$((falhas+1)); echo "FALHA: duas guardas, ordem 1 (rc=$rc)"; echo "$out" | head -3; }
echo 'import os  # noqa' > src/b.py; $G add src/b.py
out=$(PATH="$W/outra/bin:$BIN:$PATH" timeout 20 git commit -qm duas 2>&1); rc=$?
total=$((total+1)); { [ $rc = 1 ] && grep -q 'recusado pelo piso' <<<"$out"; } || { falhas=$((falhas+1)); echo "FALHA: duas guardas, ordem 2 (rc=$rc)"; echo "$out" | head -3; }

# trabalho em andamento: ramo wip/* nao roda o piso; a branch protegida continua protegida
novo wip1; $G switch -qc wip/feat; echo 'import os  # noqa' > src/b.py; $G add src/b.py
roda 0 - "commit em wip/ nao roda o piso" git commit -qm "wip: meio"
roda 0 - "push de wip/ nao roda o piso" git push -q origin wip/feat
roda 1 'push direto na main recusado' "wip/ para a main continua recusado" git push -q origin wip/feat:main
$G switch -q feat
roda 0 - "push de feat para um wip/ no remoto nao roda o piso" git push -q origin feat:wip/outro
roda 1 'recusado pelo piso' "o mesmo conteudo fora de wip/ e recusado" git push -q origin wip/feat:feat
echo 'def g(): return 2' >> src/a.py; $G commit -qam limpo
roda 0 - "--all pula o wip/ e confere o resto" git push -q --all origin

# branch protegida declarada no PISO.md
novo prot1; $G switch -q main; printf '# piso\n\nBranch protegida: nenhuma\n' > PISO.md; $G add PISO.md
roda 0 - "Branch protegida: nenhuma libera commit na main" git commit -qm declara
roda 0 - "e push na main, com o piso conferindo" git push -q origin main
echo 'import os  # noqa' > src/c.py; $G add src/c.py
roda 1 'recusado pelo piso' "o piso continua valendo na main liberada" git commit -qm x
$G reset -q --hard; $G clean -qfd
printf '# piso\n\n- **Branch protegida:** `develop`\n' > PISO.md; $G commit -qam develop
$G switch -qc develop
roda 1 'commit direto na develop recusado' "a branch declarada fica protegida" git commit -qm x --allow-empty

# guardar.sh: copia de seguranca sem mexer na pasta, no indice nem no ramo
GUARDAR=$RAIZ/scripts/guardar.sh
novo guard1; echo 'def g(): return 2' >> src/a.py; echo novo > solto.txt; $G add src/a.py; echo 'mais' >> src/a.py
antes=$($G status --porcelain; $G rev-parse HEAD; $G diff --cached | md5sum)
roda 0 'wip/feat em' "guardar envia wip/feat" bash "$GUARDAR"
depois=$($G status --porcelain; $G rev-parse HEAD; $G diff --cached | md5sum)
total=$((total+1)); [ "$antes" = "$depois" ] || { falhas=$((falhas+1)); echo "FALHA: guardar mexeu na pasta ou no indice"; }
total=$((total+1)); { $G -C ../guard1.git show wip/feat:solto.txt | grep -q novo && $G -C ../guard1.git show wip/feat:src/a.py | grep -q mais; } || { falhas=$((falhas+1)); echo "FALHA: wip/feat nao tem o estado da pasta"; }
roda 0 'nada novo' "guardar sem mudanca nao grava de novo" bash "$GUARDAR"
# conteiner novo: clona, muda e guarda continuando do wip/ do remoto
$G push -q origin feat; cd "$W" && $G clone -q -b feat guard1.git guard1b 2>/dev/null && cd guard1b
echo 'outra' >> src/a.py
roda 0 'wip/feat em' "guardar em clone novo continua o wip/ do remoto" bash "$GUARDAR"
total=$((total+1)); $G -C ../guard1.git merge-base --is-ancestor "$($G -C ../guard1.git rev-parse wip/feat~1)" wip/feat && [ "$($G -C ../guard1.git rev-list --count wip/feat)" -ge 3 ] || { falhas=$((falhas+1)); echo "FALHA: wip/ nao continuou do anterior"; }

# git falso antes da guarda, que chama de volta o "git de verdade" que achou (a propria guarda): sem laco (#3)
novo laco1; mkdir -p "$W/falso/bin"
cat > "$W/falso/bin/git" <<'FALSO'
#!/usr/bin/env bash
for a in "$@"; do [ "$a" = diff ] && { echo "diff quebrado" >&2; exit 128; }; done
exec "$TV_GIT" "$@"
FALSO
chmod +x "$W/falso/bin/git"
cab=$($G rev-parse HEAD)
out=$(PATH="$W/falso/bin:$CAM" TV_GIT="$BIN/git" timeout 20 git cat-file -e "$cab^{commit}" 2>&1); rc=$?
total=$((total+1)); [ $rc = 0 ] || { falhas=$((falhas+1)); echo "FALHA: git falso antes da guarda (rc=$rc)"; echo "$out" | head -3; }
out=$(PATH="$W/falso/bin:$CAM" TV_GIT="$BIN/git" timeout 20 git diff 2>&1); rc=$?
total=$((total+1)); { [ $rc = 128 ] && grep -q 'diff quebrado' <<<"$out"; } || { falhas=$((falhas+1)); echo "FALHA: o git falso deixou de agir (rc=$rc)"; }
# guarda e git falso que se chamam pelo PATH inteiro (guarda chamada por caminho, fora do PATH): o corte de laco para
out=$(PATH="$W/falso/bin:$PATH" TV_GIT="$BIN/git" timeout 20 "$BIN/git" status 2>&1); rc=$?
total=$((total+1)); { [ $rc = 126 ] && grep -q 'laco entre a guarda' <<<"$out"; } || { falhas=$((falhas+1)); echo "FALHA: corte de laco (rc=$rc)"; echo "$out" | tail -2; }
roda 0 - "ESTEIRA_GIT_REAL escolhe o git de verdade" env ESTEIRA_GIT_REAL="$G" PATH="$W/falso/bin:$PATH" TV_GIT="$BIN/git" "$BIN/git" status

echo "wrapper.sh: $((total-falhas))/$total ok"; rm -rf "$W"; [ $falhas = 0 ]
