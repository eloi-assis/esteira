# Estado da esteira para a linha de status. Uso: bash estado.sh  (no diretorio do projeto)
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
