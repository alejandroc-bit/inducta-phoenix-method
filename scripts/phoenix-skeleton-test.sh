#!/usr/bin/env bash
# Pruebas del esqueleto (phoenix-skeleton.sh) y del tamaño de contexto (phoenix-context-size.sh). graphify es simulado.
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SKEL="$HERE/phoenix-skeleton.sh"
SIZE="$HERE/phoenix-context-size.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (quería $2, salió $3)"; FAILS=$((FAILS+1)); fi; }
unset PHOENIX_CONTEXT_DIR

# --- graphify simulado: registra su llamada
mkdir -p "$T/bin"
cat > "$T/bin/graphify" <<'EOF'
#!/bin/sh
echo "$*" >> "$STUB_LOG"
[ "${STUB_FAIL:-0}" = 1 ] && exit 1
exit 0
EOF
chmod +x "$T/bin/graphify"
export STUB_LOG="$T/graphify.log"
export PATH="$T/bin:$PATH"

# --- esqueleto en carpeta nueva
P="$T/nuevo"
OUT=$("$SKEL" "$P" 2>&1); RC=$?
check "esqueleto sale 0" 0 "$RC"
for f in CONTEXT.md CLAUDE.md docs/norte.md docs/juez.md docs/decisiones.md docs/areas/.gitkeep docs/specs/.gitkeep; do
  [ -e "$P/$f" ] && r=1 || r=0
  check "crea $f" 1 "$r"
done
check "juez.md: encabezado Usos reales" 1 "$(grep -c '^## Usos reales$' "$P/docs/juez.md")"
check "juez.md: encabezado Qué bloquea" 1 "$(grep -c '^## Qué bloquea$' "$P/docs/juez.md")"
check "juez.md: encabezado Comandos de prueba" 1 "$(grep -c '^## Comandos de prueba$' "$P/docs/juez.md")"
check "juez.md: encabezado Excepciones aceptadas" 1 "$(grep -c '^## Excepciones aceptadas$' "$P/docs/juez.md")"
check "juez.md: bloque de comandos vacío" 0 "$(awk '/^## Comandos de prueba$/{s=1;next} /^## /{s=0} s && /^```/{f=!f; next} s && f && NF' "$P/docs/juez.md" | wc -l | tr -d ' ')"
check "juez.md: el bloque existe (dos cercas)" 2 "$(awk '/^## Comandos de prueba$/{s=1;next} /^## /{s=0} s && /^```/' "$P/docs/juez.md" | wc -l | tr -d ' ')"
check "CONTEXT.md es tabla Si vas a tocar | Lee | Prueba con" 1 "$(grep -c '^| Si vas a tocar | Lee | Prueba con |$' "$P/CONTEXT.md")"
check "imprime lo creado" 1 "$(echo "$OUT" | grep -c '^creados: .*CONTEXT.md')"

# --- nunca pisa archivos existentes
Q="$T/existente"; mkdir -p "$Q"
echo "mi contexto" > "$Q/CONTEXT.md"
OUT=$("$SKEL" "$Q" 2>&1)
check "no pisa CONTEXT.md" "mi contexto" "$(cat "$Q/CONTEXT.md")"
check "imprime lo conservado" 1 "$(echo "$OUT" | grep -c '^conservados: .*CONTEXT.md')"
check "sí crea lo que faltaba" 1 "$([ -f "$Q/docs/juez.md" ] && echo 1 || echo 0)"

# --- graphify: en repo git lo instala; fuera de git sólo avisa; si falla, no rompe
G="$T/repo"; mkdir -p "$G"; git init -q "$G"
rm -f "$STUB_LOG"; "$SKEL" "$G" >/dev/null 2>&1
check "en repo git corre graphify hook install" "hook install" "$(cat "$STUB_LOG" 2>/dev/null)"
N="$T/sinrepo"; rm -f "$STUB_LOG"
OUT=$("$SKEL" "$N" 2>&1)
check "fuera de git no llama a graphify" 0 "$([ -f "$STUB_LOG" ] && echo 1 || echo 0)"
check "fuera de git avisa en una línea" 1 "$(echo "$OUT" | grep -c 'no es un repo git')"
F="$T/fallo"; git init -q "$F"
STUB_FAIL=1 "$SKEL" "$F" >/dev/null 2>&1; RC=$?
check "graphify que falla no rompe el esqueleto" 0 "$RC"
check "graphify que falla deja los archivos" 1 "$([ -f "$F/CONTEXT.md" ] && echo 1 || echo 0)"

# --- tamaño de contexto
check "esqueleto recién hecho cabe en el límite" 0 "$("$SIZE" "$P" >/dev/null 2>&1; echo $?)"
S="$T/tam"; mkdir -p "$S/docs/areas"
seq 1 60 > "$S/CLAUDE.md"; check "60 líneas pasan" 0 "$("$SIZE" "$S" >/dev/null 2>&1; echo $?)"
seq 1 61 > "$S/CLAUDE.md"; check "61 líneas avisan" 1 "$("$SIZE" "$S" >/dev/null 2>&1; echo $?)"
check "el aviso nombra CLAUDE.md" 1 "$("$SIZE" "$S" | grep -c '^AVISO CLAUDE.md: 61 líneas')"
seq 1 60 > "$S/CLAUDE.md"; seq 1 61 > "$S/CONTEXT.md"; check "CONTEXT.md de 61 avisa" 1 "$("$SIZE" "$S" >/dev/null 2>&1; echo $?)"
seq 1 61 > "$S/CONTEXT.md"; seq 1 61 > "$S/docs/juez.md"; check "juez.md de 61 avisa" 1 "$("$SIZE" "$S" >/dev/null 2>&1; echo $?)"
rm -f "$S/CONTEXT.md" "$S/docs/juez.md"
seq 1 120 > "$S/docs/areas/zona.md"; check "área de 120 líneas pasa" 0 "$("$SIZE" "$S" >/dev/null 2>&1; echo $?)"
seq 1 121 > "$S/docs/areas/zona.md"; check "área de 121 líneas avisa" 1 "$("$SIZE" "$S" >/dev/null 2>&1; echo $?)"
check "área de 121 se nombra" 1 "$("$SIZE" "$S" | grep -c '^AVISO docs/areas/zona.md: 121 líneas')"
rm -f "$S/docs/areas/zona.md"
check "archivos que faltan no son error" 0 "$("$SIZE" "$T/vacio" >/dev/null 2>&1; echo $?)"
mkdir -p "$T/vacio"; check "carpeta vacía sale 0" 0 "$("$SIZE" "$T/vacio" >/dev/null 2>&1; echo $?)"

echo "fallos: $FAILS"; [ "$FAILS" -eq 0 ]
