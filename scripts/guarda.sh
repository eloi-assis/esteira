#!/usr/bin/env bash
# Guarda da esteira em ganchos do git: vale para qualquer agente, modelo ou pessoa que use este clone.
#   guarda.sh pre-commit                   recusa commit na branch protegida e roda o piso no que vai ser gravado
#   guarda.sh pre-push <remoto> <url>      recusa push na branch protegida e roda o piso em cada branch enviada
# Ramos wip/* guardam trabalho em andamento e nao rodam o piso. Quem chama e .githooks/ (ou o gerenciador de
# ganchos do projeto). E guarda-corpo contra deslize, nao barreira: --no-verify passa; quem barra e o CI.
set -uo pipefail

aviso() { echo "esteira: $*" >&2; }
tem() { git rev-parse -q --verify "$1" >/dev/null 2>&1; }

gancho=${1:-}
top=$(git rev-parse --show-toplevel) || exit 1
remoto=origin
if [ "$gancho" = pre-push ] && git remote get-url "${2:-}" >/dev/null 2>&1; then remoto=$2; fi

# a branch principal: a do remoto, senao main, master ou trunk
principal=""
if ref=$(git symbolic-ref -q --short "refs/remotes/$remoto/HEAD") && tem "refs/remotes/$ref"; then
  principal=${ref#"$remoto"/}
else
  for b in main master trunk; do
    if tem "refs/heads/$b" || tem "refs/remotes/$remoto/$b"; then principal=$b; break; fi
  done
fi
[ -n "$principal" ] || principal=main
base=""
if tem "refs/remotes/$remoto/$principal"; then base="$remoto/$principal"
elif tem "refs/heads/$principal"; then base=$principal; fi

# branch protegida: a principal, salvo linha "Branch protegida: <nome>" (ou "nenhuma") no PISO.md
protegida=$principal
declarada=$(sed -n 's/^[[:space:]*>|-]*[Bb]ranch protegida[*]*:[*[:space:]`]*\([^[:space:]*|`]*\).*/\1/p' "$top/PISO.md" 2>/dev/null | head -1)
case "$declarada" in "") ;; nenhuma|Nenhuma|NENHUMA) protegida="" ;; *) protegida=$declarada ;; esac
eh_protegida() { [ -n "$protegida" ] && [ "$1" = "$protegida" ]; }

aqui=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
piso="$top/scripts/piso.py"; [ -f "$piso" ] || piso="$aqui/piso.py"

rodar_piso() {
  local codigo
  [ -f "$piso" ] || { aviso "aviso: scripts/piso.py nao encontrado; segue sem checar o piso."; return 0; }
  command -v python3 >/dev/null || { aviso "aviso: python3 nao encontrado; segue sem checar o piso."; return 0; }
  (cd "$top" && PISO_BASE=$base python3 "$piso" "$@") >&2; codigo=$?
  [ $codigo = 0 ] && return 0
  if [ $codigo = 1 ]; then aviso "recusado pelo piso."; else aviso "recusado: o piso nao conseguiu rodar (codigo $codigo)."; fi
  return 1
}

case "$gancho" in
  pre-commit)
    branch=$(git symbolic-ref -q --short HEAD)
    if eh_protegida "$branch" && tem HEAD; then
      aviso "commit direto na $protegida recusado. Crie uma branch (git switch -c <nome>) e leve a mudanca por pull request."
      exit 1
    fi
    case "$branch" in wip/*) exit 0 ;; esac
    # merge, revert e cherry-pick trazem mudancas ja revisadas; o push confere o resultado
    for f in MERGE_HEAD REVERT_HEAD CHERRY_PICK_HEAD; do tem "$f" && exit 0; done
    rodar_piso --staged || exit 1
    ;;
  pre-push)
    while read -r _ local_sha destino remoto_sha; do
      case "$destino" in refs/heads/*) ;; *) continue ;; esac
      b=${destino#refs/heads/}
      if [[ $local_sha =~ ^0+$ ]]; then
        eh_protegida "$b" && { aviso "apagar a $protegida no remoto recusado."; exit 1; }
        continue
      fi
      if eh_protegida "$b" && ! [[ $remoto_sha =~ ^0+$ ]]; then   # zeros: primeira publicacao, liberada
        aviso "push direto na $protegida recusado. Envie uma branch e abra pull request; a $protegida so recebe com o CI verde."
        exit 1
      fi
      case "$b" in wip/*) continue ;; esac
      rodar_piso --tip "$local_sha" </dev/null || exit 1
    done
    ;;
  *) echo "uso: guarda.sh pre-commit | guarda.sh pre-push <remoto> <url>" >&2; exit 2 ;;
esac
exit 0
