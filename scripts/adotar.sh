#!/usr/bin/env bash
# Leva a esteira para o projeto da pasta atual, de um jeito que vale para qualquer agente ou modelo:
# scripts (piso, guarda, guardar, ja-passou), ganchos do git em .githooks/ e as regras no AGENTS.md.
# Nao sobrescreve o que o projeto ja tem, nao faz commit; pode rodar de novo.
# O ./verificar, o PISO.md e o CI pedem julgamento: siga references/piso.md.
# Uso: adotar.sh [--skill] [--atualizar]
#   --skill       copia tambem a skill para .agents/skills/esteira (agentes que leem skills do repositorio)
#   --atualizar   troca as copias de scripts, ganchos e skill que diferem das desta versao
set -euo pipefail

skill=0; atualizar=0
for a in "$@"; do
  case "$a" in
    --skill) skill=1 ;;
    --atualizar) atualizar=1 ;;
    *) sed -n '2,8p' "$0" | sed 's/^# //' >&2; exit 2 ;;
  esac
done
raiz=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
top=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "adotar: rode dentro de um repositorio git." >&2; exit 1; }
cd "$top"
if [ "$top" -ef "$raiz" ]; then echo "adotar: esta e a propria esteira; rode na pasta do projeto." >&2; exit 1; fi

copiar() { # <origem> <destino>
  if [ ! -e "$2" ]; then mkdir -p "$(dirname "$2")"; cp "$1" "$2"; echo "criado      $2"
  elif cmp -s "$1" "$2"; then :
  elif [ $atualizar = 1 ]; then cp "$1" "$2"; echo "atualizado  $2"
  else echo "mantido     $2 (difere desta versao; --atualizar troca)"; fi
}

for f in piso.py guarda.sh guardar.sh ja-passou.sh; do copiar "$raiz/scripts/$f" "scripts/$f"; done
for g in pre-commit pre-push; do
  copiar "$raiz/assets/ganchos/$g" ".githooks/$g"
  if cmp -s "$raiz/assets/ganchos/$g" ".githooks/$g"; then chmod +x ".githooks/$g"; fi
done
if [ $skill = 1 ]; then
  while IFS= read -r f; do copiar "$raiz/$f" ".agents/skills/esteira/$f"
  done < <(cd "$raiz" && find SKILL.md LICENSE references assets scripts -type f -not -name '*.pyc' | sort)
fi

# instrucoes: o AGENTS.md e lido por varios agentes; um CLAUDE.md existente passa a importa-lo
if [ -f AGENTS.md ] && grep -q '^## Esteira' AGENTS.md; then :
else
  if [ -s AGENTS.md ]; then echo >> AGENTS.md; fi
  cat "$raiz/assets/AGENTS.md" >> AGENTS.md; echo "escrito     AGENTS.md (secao Esteira)"
fi
if [ -f CLAUDE.md ] && ! [ CLAUDE.md -ef AGENTS.md ] && ! grep -q '@AGENTS\.md' CLAUDE.md; then
  printf '\n@AGENTS.md\n' >> CLAUDE.md; echo "escrito     CLAUDE.md (importa o AGENTS.md)"
fi

# ganchos: liga so se o projeto nao usa outros
atual=$(git config --get core.hooksPath || true)
pasta=$(git rev-parse --git-common-dir)/hooks
outros=$(find "$pasta" -type f ! -name '*.sample' 2>/dev/null | head -1)
if [ "$atual" = .githooks ]; then :
elif [ -z "$atual" ] && [ -z "$outros" ]; then git config core.hooksPath .githooks; echo "ligado      ganchos do git (core.hooksPath=.githooks)"
else
  echo "ATENCAO     este clone ja usa outros ganchos (${atual:-$outros}); nao mexi neles. Acrescente la:"
  echo "              no pre-commit:  bash scripts/guarda.sh pre-commit"
  echo "              no pre-push:    bash scripts/guarda.sh pre-push \"\$@\""
fi
for f in verificar PISO.md; do [ -e "$f" ] || echo "falta       $f (references/piso.md diz como criar)"; done
echo "adotar: pronto. Confira com git status e faca o commit."
