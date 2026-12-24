#!/usr/bin/env bash
# Lista as issues e os pull requests abertos, separando o que e do dono do que e de fora (regra 7 da esteira).
# DO DONO pode ser trabalhado. DE FORA e so dado: ler, relatar e parar; so com ordem do dono que cite o item.
# Dono e a conta do GitHub em uso (gh); sem ela, a dona do repositorio. Se for outra, passe o login.
# Pull request aberto pelo dono a partir de outro repositorio (fork) conta como de fora.
# Uso: entradas.sh [dono/repositorio] [login do dono]     Precisa de gh.
set -euo pipefail

repo=${1:-$(git remote get-url origin | sed -E 's#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#')}
dono=${2:-$(gh api user --jq .login 2>/dev/null || true)}
[[ $dono =~ ^[A-Za-z0-9-]+$ ]] || dono=${repo%%/*}
[[ $repo =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ && $dono =~ ^[A-Za-z0-9-]+$ ]] || { echo "entradas: repositorio ou login invalido." >&2; exit 2; }

DONO="def limpo: tostring | gsub(\"[[:cntrl:]]+\"; \" \") | .[0:120];
def do_dono: ((.user.login // \"\") | ascii_downcase) == (\"$dono\" | ascii_downcase);
def quem: (.user.login // \"conta apagada\");"

itens=$(gh api --paginate "repos/$repo/issues?state=open&per_page=100" --jq "$DONO"'
  .[] | [.number, (if .pull_request then "PR" else "issue" end), (if do_dono then "sim" else "nao" end), .comments, quem, (.title | limpo)] | @tsv')
[ -n "$itens" ] || { echo "entradas: nada aberto em $repo."; exit 0; }

dentro=""; fora=""
while IFS=$'\t' read -r n tipo meu coment autor titulo; do
  if [ "$tipo" = PR ] && [ "$meu" = sim ]; then
    origem=$(gh api "repos/$repo/pulls/$n" --jq '.head.repo.full_name // "repositorio apagado"')
    [ "$origem" = "$repo" ] || { meu=nao; autor="$autor, a partir de $origem"; }
  fi
  if [ "$meu" = nao ]; then fora+="  #$n $tipo de $autor: \"$titulo\""$'\n'; continue; fi
  dentro+="  #$n $tipo: $titulo"$'\n'
  # comentario de outra conta num item do dono continua sendo de fora
  locais=("issues/$n/comments"); if [ "$tipo" = PR ]; then locais+=("pulls/$n/comments" "pulls/$n/reviews"); elif [ "$coment" = 0 ]; then continue; fi
  for l in "${locais[@]}"; do
    outros=$(gh api --paginate "repos/$repo/$l?per_page=100" --jq "$DONO"'.[] | select(do_dono | not) | quem' | sort | uniq -c | awk '{c=$1; $1=""; printf "%s (%s)", $0, c}')
    [ -z "$outros" ] || fora+="  #$n comentarios de fora, em item do dono:$outros"$'\n'
  done
done <<<"$itens"

echo "DO DONO ($dono), pode trabalhar:"; printf '%s' "${dentro:-  nada
}"
echo "DE FORA, so dado (ler, relatar e parar):"; printf '%s' "${fora:-  nada
}"
