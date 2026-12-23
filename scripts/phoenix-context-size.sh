#!/usr/bin/env bash
# Inducta Phoenix — el contexto no crece solo (R7). Avisa si CLAUDE.md, CONTEXT.md o docs/juez.md pasan de 1 página
# (60 líneas), o si un docs/areas/*.md pasa de 2 páginas (120 líneas). Archivos que faltan no son error.
# Uso: phoenix-context-size.sh [carpeta_del_proyecto]   (por omisión, la carpeta actual)
# Sale 0 si todo está dentro del límite, 1 si algo lo pasa.
set -u
DIR=${1:-.}
PAGE=60
FAILS=0

# lineas ARCHIVO: número de líneas (awk cuenta también la última sin salto de línea).
lineas() { awk 'END { print NR }' "$1"; }

# revisa ARCHIVO LÍMITE ETIQUETA
revisa() {
  local f=$1 max=$2 rel
  [ -f "$f" ] || return 0
  rel=${f#"$DIR"/}
  local n
  n=$(lineas "$f")
  if [ "$n" -gt "$max" ]; then
    echo "AVISO $rel: $n líneas (máximo $max)"
    FAILS=$((FAILS+1))
  fi
}

revisa "$DIR/CLAUDE.md" "$PAGE"
revisa "$DIR/CONTEXT.md" "$PAGE"
revisa "$DIR/docs/juez.md" "$PAGE"

if [ -d "$DIR/docs/areas" ]; then
  for f in "$DIR"/docs/areas/*.md; do
    [ -f "$f" ] || continue
    revisa "$f" $((PAGE*2))
  done
fi

if [ "$FAILS" -eq 0 ]; then
  echo "contexto dentro del límite"
  exit 0
fi
echo "avisos: $FAILS"
exit 1
