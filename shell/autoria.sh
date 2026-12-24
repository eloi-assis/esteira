#!/usr/bin/env bash
# De quem e uma issue ou pull request? Uso: autoria.sh <dono/repositorio, ou vazio para o da pasta> <numero>
# Imprime "dono", ou "fora <conta>". Sai com erro quando nao consegue conferir (quem chama trata como de fora).
# "Dono" e a conta do GitHub em uso (a do dono, com que o agente trabalha); sem ela, a dona do repositorio.
set -euo pipefail
repo=${1:-}; n=$2
[[ $n =~ ^[0-9]+$ ]] || exit 1
[ -n "$repo" ] || repo=$(git remote get-url origin | sed -E 's#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#')
[[ $repo =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || exit 1
eu=$(gh api user --jq .login 2>/dev/null) || eu=""
[[ $eu =~ ^[A-Za-z0-9-]+$ ]] || eu=${repo%%/*}
IFS=$'\t' read -r autor tipo < <(gh api "repos/$repo/issues/$n" --jq '[(.user.login // "conta-apagada"), (if .pull_request then "pr" else "issue" end)] | @tsv')
[ -n "${tipo:-}" ] || exit 1
if [ "${autor,,}" != "${eu,,}" ]; then echo "fora $autor"; exit 0; fi
if [ "$tipo" = pr ]; then
  origem=$(gh api "repos/$repo/pulls/$n" --jq '.head.repo.full_name // "repositorio-apagado"')
  # pull request do dono, mas com codigo que mora no repositorio de outra conta
  [ "${origem%%/*}" = "$autor" ] || [ "${origem,,}" = "${repo,,}" ] || { echo "fora $origem"; exit 0; }
fi
echo dono
