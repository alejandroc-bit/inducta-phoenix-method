#!/usr/bin/env bash
# Pruebas del juez acotado (proyectos con docs/juez.md). Sin gastar cuota: los modelos son simulados.
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
ROUTER="$HERE/smart-rescue.sh"
unset PHOENIX_AUTHOR PHOENIX_BASE PHOENIX_DRY_RUN PHOENIX_ROUNDS_RESET PHOENIX_MAX_ROUNDS PHOENIX_PRESSURE_CLAUDE PHOENIX_PRESSURE_CODEX PHOENIX_PRESSURE_GEMINI
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (quería $2, salió $3)"; FAILS=$((FAILS+1)); fi; }
has() { grep -q -- "$1" "$2" 2>/dev/null && echo 1 || echo 0; }

# --- juez simulado: guarda argumentos, cuenta llamadas y responde lo que diga $STUB_DIR/reply
mkdir -p "$T/bin"
cat > "$T/bin/codex" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/args"; echo x >> "$STUB_DIR/calls"
echo "tokens used" >&2; echo "1,234" >&2
cat "$STUB_DIR/reply"
EOF
cp "$T/bin/codex" "$T/bin/agy"
cat > "$T/bin/claude" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/args"; echo x >> "$STUB_DIR/calls"
if [ -e "$STUB_DIR/json" ]; then cat "$STUB_DIR/json"; else cat "$STUB_DIR/reply"; fi
EOF
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" STUB_DIR="$T" PHOENIX_DEPTH=0 PHOENIX_PRESSURE=0 PHOENIX_PRESSURE_CODEX=0 PHOENIX_PRESSURE_GEMINI=0 \
  PHOENIX_COOLDOWN_DIR="$T/cool" PHOENIX_LEDGER="$T/ledger.tsv" PHOENIX_MEDICION="$T/medicion.tsv"

pass_reply() { printf 'todo bien\nVERDICT: PASS\n' > "$T/reply"; }
fail_reply() { printf 'BLOQUEANTE: a.txt:1 se rompe\nUso: exportar el reporte\nReproducir: cat a.txt\nSe pierde: el reporte\nVERDICT: FAIL\n' > "$T/reply"; }
raw_reply() { printf '%b\nVERDICT: FAIL\n' "$1" > "$T/reply"; }

g() { git -C "$REPO" -c user.name=t -c user.email=t@t.test "$@"; }
commit() { g add -A; g commit -qm "${1:-cambio}"; }
juez() {  # líneas de comandos como argumentos
  mkdir -p "$REPO/docs"
  { printf '# Juez\n\n## Usos reales\n- exportar el reporte\n\n## Qué bloquea\n- perder datos\n\n## Comandos de prueba\n```\n'
    for c in "$@"; do printf '%s\n' "$c"; done
    printf '```\n\n## Excepciones aceptadas\n- EXCEPCION-UNO\n'; } > "$REPO/docs/juez.md"
}
N=0
new_repo() {  # $1 = Nivel, $2 = Riesgo (opcional), resto = comandos
  local nivel=$1 riesgo=$2; shift 2
  N=$((N+1)); REPO="$T/repo$N"; mkdir "$REPO"; git init -q -b main "$REPO"
  echo a > "$REPO/a.txt"; juez "$@"; commit base
  g checkout -qb rama
  { printf '# Cambio\n\n**Nivel: %s.** Estado: aprobado.\n' "$nivel"; [ -n "$riesgo" ] && echo "Riesgo: $riesgo"; echo "R1: algo"; } > "$REPO/spec.md"
  echo b > "$REPO/a.txt"; commit
  rm -f "$T/calls" "$T/args"; : > "$T/medicion.tsv"; pass_reply
}
review() { "$ROUTER" REVIEWER "${1:-spec.md}" "$REPO" >"$T/out" 2>"$T/err"; echo $?; }
calls() { if [ -f "$T/calls" ]; then wc -l < "$T/calls" | tr -d ' '; else echo 0; fi; }
rec() { echo "$REPO/.git/phoenix/pass-$(g rev-parse HEAD)"; }
reviewer_of() { sed -n 's/^reviewer=//p' "$(rec)" 2>/dev/null; }
last() { tail -1 "$T/medicion.tsv" | cut -f"$1"; }

# --- R1: Trivial sólo pruebas
new_repo Trivial "" "echo SALIDA-TRIVIAL"
check "Trivial con pruebas en verde pasa" 0 "$(review)"
check "  ...sin juez" 0 "$(calls)"
check "  ...registrado como tests" tests "$(reviewer_of)"
check "  ...anotado en medición" "REVIEWER tests_pass sin_dato 0" "$(last 4) $(last 9) $(last 10) $(last 8)"
echo c > "$REPO/a.txt"; commit
check "'-' es Trivial" 0 "$(review -)"
check "  ...sin juez" 0 "$(calls)"
check "  ...y registra spec=trivial" 1 "$(has '^spec=trivial$' "$(rec)")"
new_repo Trivial "" "echo ROJO; false"
check "Trivial en rojo sale 3" 3 "$(review)"
check "  ...sin PASS" 0 "$([ -f "$(rec)" ] && echo 1 || echo 0)"
check "  ...imprime la salida" 1 "$(has ROJO "$T/out")"
check "  ...anotado tests_fail" tests_fail "$(last 9)"

new_repo Estándar "" "echo SALIDA-PRUEBA"
check "Estándar llama a un juez" 0 "$(review)"
check "  ...una vez" 1 "$(calls)"
new_repo Completo "" "true"
check "Completo llama a un juez" "0 1" "$(review) $(calls)"
new_repo Trivial "sí" "true"
check "Riesgo manda sobre Trivial" "0 1" "$(review) $(calls)"
new_repo "Estándar | Completo" "" "true"
check "plantilla sin elegir nivel va al juez" "0 1" "$(review) $(calls)"

# --- R2: expediente
new_repo Estándar "" "echo SALIDA-PRUEBA"
review >/dev/null
check "expediente: reglas acotadas" 1 "$(has 'juez acotado' "$T/args")"
check "expediente: juez.md" 1 "$(has EXCEPCION-UNO "$T/args")"
check "expediente: spec" 1 "$(has 'R1: algo' "$T/args")"
check "expediente: diff" 1 "$(has '^+b$' "$T/args")"
check "expediente: salida de pruebas" 1 "$(has '^SALIDA-PRUEBA$' "$T/args")"
new_repo Estándar "" "true"
awk 'BEGIN{for(i=0;i<20000;i++) print "linea larga numero " i}' > "$REPO/grande.txt"; commit
check "diff enorme: juzga" 0 "$(review)"
check "  ...avisa que está recortado" 1 "$(has 'DIFF RECORTADO' "$T/args")"
check "  ...cabe en un argumento" 1 "$([ "$(wc -c < "$T/args")" -lt 128000 ] && echo 1 || echo 0)"
new_repo Estándar "" "true"
PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=1.8 PHOENIX_PRESSURE_GEMINI=1.8 review >/dev/null
check "claude acotado: 30 turnos" 30 "$(awk 'p{print; exit} /^--max-turns$/{p=1}' "$T/args")"

# --- R13: comandos en paralelo
WAIT='for i in $(seq 100); do [ -e ../OTRO ] && exit 0; sleep 0.1; done; exit 1'
new_repo Trivial "" "touch ../p1; ${WAIT/OTRO/p2}" "touch ../p2; ${WAIT/OTRO/p1}"
check "dos comandos corren a la vez" 0 "$(review)"
new_repo Trivial "" "true" "echo SEGUNDO-ROJO; false"
check "falla si cualquiera falla" 3 "$(review)"
check "  ...y muestra cuál" 1 "$(has SEGUNDO-ROJO "$T/out")"
new_repo Trivial "" "seq 1 5000; false"
review >/dev/null
check "salida recortada por el final" "0 1" "$(has '^10$' "$T/out") $(has '^5000$' "$T/out")"
new_repo Estándar "" "false"
check "pruebas en rojo: exit 3 sin juez" "3 0" "$(review) $(calls)"
pass_reply; echo ok > "$REPO/x"; juez "true"; commit
check "  ...y no consumió ronda" "0 1" "$(review) $(calls)"
new_repo Estándar "" "# sólo comentario"
check "sin comandos en juez.md muere" 1 "$(review)"
check "  ...con mensaje claro" 1 "$(has 'Comandos de prueba' "$T/err")"
new_repo Trivial "" "echo x >> \"$T/real\""
REAL_CMD="echo x >> \"$T/repo$N/a.txt\""; juez "$REAL_CMD"; commit
check "pruebas que tocan la carpeta real: anulado" 1 "$(review)"

# --- R3: bloqueante completo
new_repo Estándar "" "true"; fail_reply
check "FAIL con bloqueante completo sale 3" 3 "$(review)"
new_repo Estándar "" "true"
raw_reply '- **BLOQUEANTE 1**: a.txt:1\n  - **Uso real:** exportar\n  - **Reproducir:**\n    ```\n    cat a.txt\n    ```\n  - **Se pierde**: datos'
check "tolera markdown" 3 "$(review)"
new_repo Estándar "" "true"
raw_reply '### BLOQUEANTE: x. Uso: seguridad. Reproducir: curl x. Se pierde: la clave.'
check "tolera todo en una línea" 3 "$(review)"
new_repo Estándar "" "true"
raw_reply 'BLOQUEANTE: a\nUso: exportar\nReproducir: cat a.txt'
check "falta 'Se pierde': PASS" 0 "$(review)"
check "  ...con aviso fuerte" 1 "$(has 'AVISO' "$T/err")"
check "  ...y registrado" 1 "$([ -f "$(rec)" ] && echo 1 || echo 0)"
new_repo Estándar "" "true"
raw_reply 'BLOQUEANTE: a\nUso:\nReproducir: x\nSe pierde: y\nBLOQUEANTE: b\nUso: z'
check "datos de dos bloqueantes no se suman" 0 "$(review)"
new_repo Estándar "" "true"; raw_reply 'no me gusta'
check "FAIL sin bloqueante: PASS" 0 "$(review)"
# R6
check "el juez recibe la regla de excepciones" 1 "$(has 'Excepciones aceptadas.*nunca' "$T/args")"

# --- R4: sin riesgo, el arreglo lleva prueba
new_repo Estándar "" "true"; fail_reply; review >/dev/null; pass_reply; rm -f "$T/calls"
check "repetir sin arreglo: 3 sin juez" "3 0" "$(review) $(calls)"
echo c > "$REPO/a.txt"; commit
check "arreglo sin prueba: 3 sin juez" "3 0" "$(review) $(calls)"
check "  ...explica qué falta" 1 "$(has 'archivo de prueba' "$T/err")"
mkdir -p "$REPO/docs/tests"; echo n > "$REPO/docs/tests/nota.sh"; echo n > "$REPO/docs/test-plan.txt"; commit
check "algo en docs/ no cuenta como prueba" 3 "$(review)"
mkdir -p "$REPO/tests"; echo n > "$REPO/tests/a_test.sh"; commit
check "arreglo con prueba en verde pasa" "0 0" "$(review) $(calls)"
check "  ...como tests-after-fail" tests-after-fail "$(reviewer_of)"
echo d > "$REPO/a.txt"; commit
check "tras el PASS, el siguiente cambio se juzga" "0 1" "$(review) $(calls)"
new_repo Estándar "" "true"; fail_reply; review >/dev/null; pass_reply; rm -f "$T/calls"
printf 'Nivel: Estándar\nR2: otra cosa\n' > "$REPO/otro.md"; commit
check "otro spec en la misma rama se juzga" "0 1" "$(review otro.md) $(calls)"
new_repo Estándar "" "true"; fail_reply; review >/dev/null; rm -f "$T/calls"
g commit -q --amend -m reescrito
check "commit reescrito no abre otra ronda" "3 0" "$(review) $(calls)"
check "PHOENIX_ROUNDS_RESET vuelve a juzgar" "3 1" "$(PHOENIX_ROUNDS_RESET=1 review) $(calls)"

# --- R4/R5: con riesgo, dos rondas y decide una persona
new_repo Estándar "sí" "true"; fail_reply
check "riesgo: primera ronda" 3 "$(review)"
check "riesgo: repetir sin arreglo no gasta ronda" "3 1" "$(review) $(calls)"
echo c > "$REPO/a.txt"; commit
check "riesgo: segunda ronda" "3 2" "$(review) $(calls)"
check "  ...es de verificación" 1 "$(has 'Ronda de verificación' "$T/args")"
check "  ...sin temas nuevos en archivos sin cambios" 1 "$(has 'archivos sin cambios' "$T/args")"
check "  ...anotada como ronda 2" "2 fail" "$(last 8) $(last 9)"
echo d > "$REPO/a.txt"; commit
check "tope: sale 4 sin juez" "4 2" "$(review) $(calls)"
check "  ...y entrega los hallazgos" 1 "$(has 'BLOQUEANTE' "$T/out")"
check "  ...aunque se quite Riesgo" 4 "$(sed '/^Riesgo/d' "$REPO/spec.md" > "$T/s" && cp "$T/s" "$REPO/spec.md" && commit && review)"
pass_reply
check "PHOENIX_ROUNDS_RESET reabre" 0 "$(PHOENIX_ROUNDS_RESET=1 review)"

# --- un FAIL pendiente no se borra por el camino Trivial
new_repo Estándar "sí" "true"; fail_reply; review >/dev/null; rm -f "$T/calls"
check "'-' tras un FAIL no da PASS" "3 0" "$(review -) $(calls)"
check "  ...sin registro de PASS" 0 "$([ -f "$(rec)" ] && echo 1 || echo 0)"
printf 'Nivel: Trivial\n' > "$REPO/triv.md"; commit
check "otro spec Trivial tampoco" "3 0" "$(review triv.md) $(calls)"
check "PHOENIX_ROUNDS_RESET lo libera una persona" 0 "$(PHOENIX_ROUNDS_RESET=1 review -)"
# --- un contrato con varios niveles sólo es Trivial si todos lo son
new_repo Trivial "" "true"; printf 'Nivel: Completo\nR2: otra\n' >> "$REPO/spec.md"; commit
check "Trivial mezclado con Completo se juzga" "0 1" "$(review) $(calls)"
# --- formato y tamaño
new_repo Estándar "" "true"
raw_reply '## BLOQUEANTES\n1. a.txt:1\nUso: exportar\nReproducir: cat a.txt\nSe pierde: el reporte'
check "encabezado en plural bloquea" 3 "$(review)"
new_repo Estándar "" "true"
raw_reply '[BLOQUEANTE] a.txt:1\nUso: exportar\nReproducir: cat a.txt\nSe pierde: el reporte'
check "etiqueta entre corchetes bloquea" 3 "$(review)"
new_repo Trivial "sí" "true"; head -c 70000 /dev/zero | tr '\0' 'x' | fold -w 80 >> "$REPO/spec.md"; commit
check "Riesgo se lee en un spec grande" "0 1" "$(review) $(calls)"

new_repo Estándar "" "true"; head -c 100000 /dev/zero | tr '\0' 'y' | fold -w 80 > "$REPO/grande.txt"; head -c 40000 /dev/zero | tr '\0' 'x' | fold -w 80 >> "$REPO/spec.md"; commit
check "diff y spec grandes aún llegan al juez" "0 1" "$(review) $(calls)"
check "  ...avisando del recorte" 1 "$(has 'DIFF RECORTADO' "$T/args")"

# --- R12: medición
new_repo Estándar "" "true"; review >/dev/null
check "línea de 10 campos" 10 "$(awk -F'\t' 'END{print NF}' "$T/medicion.tsv")"
check "  ...rama, tier, ronda, resultado" "rama REVIEWER 1 pass" "$(last 3) $(last 4) $(last 8) $(last 9)"
new_repo Estándar "" "true"
PHOENIX_PRESSURE_CLAUDE=1.8 PHOENIX_PRESSURE_GEMINI=1.8 PHOENIX_PRESSURE_CODEX=0 review >/dev/null
check "tokens de codex" "codex 1234" "$(last 5) $(last 10)"
new_repo Estándar "" "true"
echo '{"type":"result","result":"ok\nVERDICT: PASS","usage":{"input_tokens":10,"output_tokens":5,"cache_read_input_tokens":100}}' > "$T/json"
check "claude en JSON: veredicto" 0 "$(PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=1.8 PHOENIX_PRESSURE_GEMINI=1.8 review)"
check "  ...tokens reales" "claude 115" "$(last 5) $(last 10)"
check "  ...salida en texto" 1 "$(has '^VERDICT: PASS$' "$T/out")"
rm -f "$T/json"
new_repo Estándar "" "true"
PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=1.8 PHOENIX_PRESSURE_GEMINI=1.8 review >/dev/null
check "claude en texto plano: sin_dato" "claude sin_dato pass" "$(last 5) $(last 10) $(last 9)"
echo tarea > "$T/task.md"; echo hecho > "$T/reply"
"$ROUTER" SCOUT "$T/task.md" "$REPO" >/dev/null 2>&1
check "otros tiers también se anotan" "SCOUT 0 ok" "$(last 4) $(last 8) $(last 9)"
check "si no se puede anotar, el router sigue" 0 "$(PHOENIX_MEDICION=/dev/null/x "$ROUTER" SCOUT "$T/task.md" "$REPO" >/dev/null 2>&1; echo $?)"

# --- sin docs/juez.md todo sigue como antes
new_repo Trivial "" "false"; g rm -q docs/juez.md; commit
check "sin juez.md: Trivial va al juez como hoy" "0 1" "$(review) $(calls)"
check "  ...con las reglas de siempre" 0 "$(has 'juez acotado' "$T/args")"

echo "fallos: $FAILS"; [ "$FAILS" -eq 0 ]
