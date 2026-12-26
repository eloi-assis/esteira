#!/usr/bin/env bash
# Guarda o trabalho em andamento: grava o estado da pasta num commit do ramo wip/<ramo atual> e envia ao
# remoto. Nao mexe na pasta, no indice nem no ramo em uso, entao pode rodar com agentes ainda editando.
# O [skip ci] na mensagem evita que a copia dispare fluxos de push e gaste minutos de CI.
# Nao e entrega: a porta (./verificar) e o piso valem no pull request e na branch protegida.
# Leva os arquivos rastreados e os novos que o .gitignore nao exclui; segredo fora do .gitignore iria junto.
# Uso: guardar.sh [remoto]   (padrao: origin)
set -euo pipefail

remoto=${1:-origin}
top=$(git rev-parse --show-toplevel)
cd "$top"
ramo=$(git symbolic-ref -q --short HEAD || echo destacado)
case "$ramo" in wip/*) alvo=$ramo ;; *) alvo=wip/$ramo ;; esac

idx=$(mktemp)
trap 'rm -f "$idx"' EXIT
atual=${GIT_INDEX_FILE:-$(git rev-parse --git-path index)}
if [ -f "$atual" ]; then cp "$atual" "$idx"; else rm -f "$idx"; fi
GIT_INDEX_FILE=$idx git add -A
arvore=$(GIT_INDEX_FILE=$idx git write-tree)

# continua o wip/ do remoto (de um conteiner anterior), senao o local
anterior=""
if git fetch -q "$remoto" "refs/heads/$alvo" 2>/dev/null; then anterior=$(git rev-parse FETCH_HEAD)
elif git rev-parse -q --verify "refs/heads/$alvo" >/dev/null; then anterior=$(git rev-parse "refs/heads/$alvo"); fi
cabeca=$(git rev-parse -q --verify HEAD || true)

if [ -n "$anterior" ] && [ "$(git rev-parse "$anterior^{tree}")" = "$arvore" ]; then
  echo "guardar: nada novo desde o ultimo commit de $alvo ($(git rev-parse --short "$anterior"))."
  exit 0
fi

pais=()
[ -n "$anterior" ] && pais+=(-p "$anterior")
# os commits de verdade do ramo entram no historico do wip/ quando ainda nao estao nele
if [ -n "$cabeca" ] && { [ -z "$anterior" ] || ! git merge-base --is-ancestor "$cabeca" "$anterior"; }; then
  pais+=(-p "$cabeca")
fi
commit=$(git commit-tree "$arvore" "${pais[@]}" -m "wip: trabalho em andamento de $ramo, nao revisado [skip ci]" \
  -m "Copia de seguranca, nao e entrega: a porta e o piso nao rodaram.")
# primeiro envia: o wip/ local so anda quando a copia ja esta no remoto
git push -q "$remoto" "$commit:refs/heads/$alvo"
git update-ref "refs/heads/$alvo" "$commit"
echo "guardar: $alvo em $(git rev-parse --short "$commit"), enviado a $remoto."
