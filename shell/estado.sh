# Estado da esteira para a faixa do mod. Uso: bash estado.sh  (no diretorio do projeto)
# Imprime chave=valor; nada quando o diretorio nao e um projeto que adotou a esteira.
top=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -f "$top/PISO.md" ] || [ -f "$top/verificar" ] || exit 0
echo "top=$top"
piso=""
if [ -f "$top/scripts/piso.py" ]; then piso="$top/scripts/piso.py"
elif [ -f "${BASH_SOURCE[0]%/*}/../scripts/piso.py" ]; then piso="${BASH_SOURCE[0]%/*}/../scripts/piso.py"   # o do proprio plugin
elif [ -f "$HOME/.claude/skills/esteira/scripts/piso.py" ]; then piso="$HOME/.claude/skills/esteira/scripts/piso.py"; fi
if [ -z "$piso" ]; then
  echo "piso=ausente"
else
  args=(); grep -q -- '--com-novos' "$piso" && args=(--com-novos)
  saida=$(cd "$top" && python3 "$piso" "${args[@]}" 2>&1); codigo=$?
  achados=$(printf '%s\n' "$saida" | grep -cE '^[^ ].*:[0-9]+: \[')
  if [ $codigo = 0 ]; then echo "piso=limpo"
  elif [ $codigo = 1 ] && [ "$achados" -gt 0 ]; then echo "piso=$achados"
  else echo "piso=erro"; fi
fi
git -C "$top" -c core.quotePath=false grep -hIoE --untracked 'piso-ok\([0-9]{4}-[0-9]{2}-[0-9]{2}\)' -- . ':!*.md' ':!*piso.py' 2>/dev/null \
  | sed -E 's/.*\(([0-9-]+)\)/datas=\1/'

# Trabalho que ainda nao esta no remoto: imprime a hora da mudanca mais antiga (nao_salvo=<segundos>).
# Compara a pasta, com os arquivos novos, ao que ja foi enviado: o ramo e a copia wip/ do guardar.sh.
# Os objetos vao para uma pasta temporaria: consultar nao engorda o repositorio.
nao_salvo() {
  local g=(git -C "$top") remoto ramo tmp arvore ref base="" quando=0 q f antiga="" m
  remoto=$("${g[@]}" remote | head -1); [ -n "$remoto" ] || return 0
  ramo=$("${g[@]}" symbolic-ref -q --short HEAD || echo destacado); ramo=${ramo#wip/}
  tmp=$(mktemp -d) || return 0
  export GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_OBJECT_DIRECTORY=$tmp/objetos GIT_INDEX_FILE=$tmp/indice
  GIT_ALTERNATE_OBJECT_DIRECTORIES=$(cd "$top" && env -u GIT_OBJECT_DIRECTORY git rev-parse --path-format=absolute --git-path objects)
  mkdir "$GIT_OBJECT_DIRECTORY"
  cp "$(cd "$top" && env -u GIT_INDEX_FILE git rev-parse --path-format=absolute --git-path index)" "$GIT_INDEX_FILE" 2>/dev/null
  if "${g[@]}" add -A 2>/dev/null && arvore=$("${g[@]}" write-tree 2>/dev/null); then
    # o wip/ local so anda depois do envio; HEAD conta quando algum ramo do remoto ja o contem
    for ref in "refs/heads/wip/$ramo" "refs/remotes/$remoto/wip/$ramo" "refs/remotes/$remoto/$ramo" HEAD; do
      "${g[@]}" rev-parse -q --verify "$ref^{commit}" >/dev/null || continue
      if [ "$ref" = HEAD ] && [ -z "$("${g[@]}" for-each-ref --contains HEAD --count=1 "refs/remotes/$remoto")" ]; then continue; fi
      if [ "$("${g[@]}" rev-parse "$ref^{tree}")" = "$arvore" ]; then rm -rf "$tmp"; return 0; fi
      q=$("${g[@]}" log -1 --format=%ct "$ref")
      if [ "$q" -ge "$quando" ]; then quando=$q; base=$ref; fi
    done
    [ -n "$base" ] || base=$("${g[@]}" hash-object -t tree /dev/null)
    while IFS= read -r -d '' f; do
      m=$(stat -c %Y "$top/$f" 2>/dev/null || stat -f %m "$top/$f" 2>/dev/null) || continue
      if [ -z "$antiga" ] || [ "$m" -lt "$antiga" ]; then antiga=$m; fi
    done < <("${g[@]}" diff --name-only --no-renames -z "$base" "$arvore")
    # so arquivos apagados: nao ha hora neles, vale a do ultimo envio
    [ -n "$antiga" ] && [ "$antiga" -gt "$quando" ] || antiga=$quando
    [ "$antiga" = 0 ] || echo "nao_salvo=$antiga"
  fi
  rm -rf "$tmp"
}
(nao_salvo)
