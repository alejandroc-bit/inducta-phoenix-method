#!/usr/bin/env bash
# Pruebas del router Phoenix. Sin gastar cuota: los modelos son simulados. La compuerta: phoenix-gate-test.sh
set -u
# Se prueban los scripts que están JUNTO a esta prueba, no los instalados.
HERE=$(cd "$(dirname "$0")" && pwd -P)
ROUTER="$HERE/smart-rescue.sh"
unset PHOENIX_AUTHOR PHOENIX_BASE PHOENIX_DRY_RUN PHOENIX_ROUNDS_RESET PHOENIX_PRESSURE_CLAUDE PHOENIX_PRESSURE_CODEX PHOENIX_PRESSURE_GEMINI
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (quería $2, salió $3)"; FAILS=$((FAILS+1)); fi; }

# --- modelos simulados: guardan sus argumentos y su carpeta
mkdir -p "$T/bin"
cat > "$T/bin/codex" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/args"; { git rev-parse --show-toplevel; git rev-parse HEAD; } > "$STUB_DIR/cwd" 2>/dev/null
[ -n "${STUB_TOUCH:-}" ] && echo x > "$STUB_TOUCH"
echo "respuesta"; echo "VERDICT: ${STUB:-PASS}"
EOF
cp "$T/bin/codex" "$T/bin/claude"; cp "$T/bin/codex" "$T/bin/agy"
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" STUB_DIR="$T" PHOENIX_DEPTH=0 PHOENIX_PRESSURE=0 PHOENIX_PRESSURE_CODEX=0 PHOENIX_PRESSURE_GEMINI=0 PHOENIX_COOLDOWN_DIR="$T/cool" PHOENIX_LEDGER="$T/ledger.tsv"
g() { git -C "$REPO" -c user.name=t -c user.email=t@t.test "$@"; }

echo '# Inducta Phoenix' > "$T/CLAUDE.md"
REPO="$T/repo"; mkdir "$REPO"; git init -q -b main "$REPO"
echo a > "$REPO/a.txt"; g add -A; g commit -qm base
g checkout -qb rama
echo "R1: algo" > "$REPO/spec.md"; echo b > "$REPO/a.txt"; g add -A; g commit -qm cambio
HEAD_SHA=$(g rev-parse HEAD)
REC="$REPO/.git/phoenix/pass-$HEAD_SHA"
review() { "$ROUTER" REVIEWER "${1:-spec.md}" "$REPO" >"$T/out" 2>"$T/err"; echo $?; }

# --- builder: principios y caja de arena
echo "tarea" > "$T/task.md"
cat > "$T/bin/agy" <<'EOF'
#!/bin/sh
exit 1
EOF
STUB_TOUCH="$REPO/nuevo" "$ROUTER" BUILDER "$T/task.md" "$REPO" >/dev/null 2>&1; rm -f "$REPO/nuevo"
check "builder recibe principios" 1 "$(grep -c 'PRINCIPIOS PHOENIX' "$T/args")"
check "codex builder limitado a la carpeta" 1 "$(grep -c -- '--sandbox=workspace-write' "$T/args")"
check "router recuerda al autor" codex "$(cat "$REPO/.git/phoenix/authors-rama" 2>/dev/null | sort -u)"
cp "$T/bin/codex" "$T/bin/agy"

# --- revisión
check "juez fresco tras un autor recordado" 0 "$(review)"
rm -f "$REPO/.git/phoenix/authors-rama" "$REC"
check "sin autor conocido juzga igual" 0 "$(review)"
export PHOENIX_AUTHOR=claude
check "mismo proveedor que el autor puede juzgar (proceso fresco)" 0 "$(PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=1.8 PHOENIX_PRESSURE_GEMINI=1.8 review)"
check "juzgó claude sobre claude" 1 "$(grep -c 'reviewer=claude' "$T/err")"
check "el PASS guarda la huella del parche" 1 "$(ls "$REPO/.git/phoenix" | grep -c '^patch-')"
STUB=FAIL review >/dev/null
echo c > "$REPO/a.txt"; g commit -qam arreglo
"$ROUTER" REVIEWER spec.md "$REPO" >/dev/null 2>&1
check "la ronda siguiente verifica los hallazgos anteriores" 1 "$(grep -c 'Ronda de verificación' "$T/args")"
check "el PASS limpia los hallazgos" 0 "$(ls "$REPO/.git/phoenix" | grep -c '^fail-')"
g reset -q --hard "$HEAD_SHA"; rm -f "$REPO/.git/phoenix/"*
echo sucio >> "$REPO/a.txt"; check "árbol sucio se niega" 1 "$(review)"; g checkout -q a.txt
echo "R1" > "$T/fuera.md"; check "spec fuera del repo se niega" 1 "$(review "$T/fuera.md")"
check "PASS sale 0" 0 "$(review)"
check "PASS queda registrado" 1 "$([ -f "$REC" ] && echo 1 || echo 0)"
check "juzga el commit en una copia aparte" "otra $HEAD_SHA" "$([ "$(sed -n 1p "$T/cwd")" != "$(cd "$REPO" && pwd -P)" ] && echo otra || echo real) $(sed -n 2p "$T/cwd")"
check "la copia se borra" 1 "$(g worktree list | wc -l | tr -d ' ')"
check "el contrato lo pone el router" 1 "$(grep -c 'R1: algo' "$T/args")"
check "FAIL sale 3" 3 "$(STUB=FAIL review)"
check "FAIL borra el registro" 0 "$([ -f "$REC" ] && echo 1 || echo 0)"
check "juez que toca la carpeta real: anulado" 1 "$(STUB_TOUCH="$REPO/intruso" review)"; rm -f "$REPO/intruso"
check "contrato trivial (mensajes de commit)" 0 "$(review -)"

cp "$T/bin/codex" "$T/stub.bak"; cp "$T/bin/claude" "$T/claude.bak"
printf '#!/bin/sh\necho x > basura; echo y >> a.txt; echo "sin veredicto"\n' > "$T/bin/codex"
printf '#!/bin/sh\nif [ -e basura ] || ! git diff --quiet; then echo "VERDICT: FAIL"; else echo "VERDICT: PASS"; fi\n' > "$T/bin/claude"
check "el segundo juez recibe la copia limpia" 0 "$(PHOENIX_AUTHOR=gemini review)"
cp "$T/stub.bak" "$T/bin/codex"; cp "$T/claude.bak" "$T/bin/claude"

# --- casos que encontró el juez (2026-12-06)
saved() { cp "$T/stub.bak" "$T/bin/codex"; cp "$T/claude.bak" "$T/bin/claude"; }
echo uno > "$REPO/suelto"
rm -f "$REPO/.git/phoenix/authors-rama"
STUB_TOUCH="$REPO/suelto" PHOENIX_PRESSURE_CODEX=0 PHOENIX_PRESSURE_GEMINI=1.8 PHOENIX_PRESSURE_CLAUDE=1.8 "$ROUTER" WORKER "$T/task.md" "$REPO" >/dev/null 2>&1
check "editar un archivo sin seguimiento cuenta como autoría" codex "$(sort -u "$REPO/.git/phoenix/authors-rama" 2>/dev/null)"
rm -f "$REPO/suelto" "$REPO/.git/phoenix/authors-rama"
g checkout -qb qa/uno; mkdir -p "$REPO/.git/phoenix"; STUB_TOUCH="$REPO/n" "$ROUTER" WORKER "$T/task.md" "$REPO" >/dev/null 2>&1; rm -f "$REPO/n"
g checkout -qb qa-uno  # (la autoría ya no bloquea al juez: se quitó la prueba de ramas parecidas)
g checkout -q rama; g branch -qD qa/uno qa-uno
mkdir "$REPO/graphify-out"; echo v1 > "$REPO/graphify-out/v"; g add -A; g commit -qm grafo
echo v2 > "$REPO/graphify-out/v"; check "grafo versionado y modificado se niega" 1 "$(review)"; g checkout -q graphify-out/v
echo "R9: acentos" > "$REPO/especificación.md"; g add -A; g commit -qm acentos
check "spec con acentos" 0 "$(review especificación.md)"
check "  ...y su contenido llega al juez" 1 "$(grep -c 'R9: acentos' "$T/args")"
ln -s spec.md "$REPO/enlace.md"; g add -A; g commit -qm enlace
check "spec que es un enlace se niega" 1 "$(review enlace.md)"
printf '#!/bin/sh\necho "VER**DICT: PASS"\n' > "$T/bin/codex"; cp "$T/bin/codex" "$T/bin/agy"; cp "$T/bin/codex" "$T/bin/claude"
check "veredicto deformado no vale" 1 "$(review)"
saved; cp "$T/stub.bak" "$T/bin/agy"
mkdir -p "$REPO/node_modules"; echo original > "$REPO/node_modules/m"; echo node_modules >> "$REPO/.git/info/exclude"
printf '#!/bin/sh\necho cambiado > node_modules/m; echo "VERDICT: PASS"\n' > "$T/bin/codex"
review >/dev/null; check "el juez no altera las dependencias reales" original "$(cat "$REPO/node_modules/m")"
printf '#!/bin/sh\ngit init -q anidado; echo sin veredicto\n' > "$T/bin/codex"
printf '#!/bin/sh\n[ -e anidado ] && echo "VERDICT: FAIL" || echo "VERDICT: PASS"\n' > "$T/bin/claude"
check "repo anidado no sobrevive entre jueces" 0 "$(PHOENIX_AUTHOR=gemini review)"
saved
SHA_NOW=$(g rev-parse HEAD); rm -f "$REPO/.git/phoenix/pass-$SHA_NOW"; mkdir "$REPO/.git/phoenix/pass-$SHA_NOW"
check "si no se puede registrar el PASS, falla" 1 "$(review)"; rmdir "$REPO/.git/phoenix/pass-$SHA_NOW"
cp "$T/task.md" "$T/rel.md"
check "prompt relativo a quien llama" 0 "$(cd "$T" && PHOENIX_DRY_RUN=1 "$ROUTER" SCOUT rel.md "$REPO" >/dev/null 2>&1; echo $?)"
mkdir -p "$T/noprinc/scripts"
cp "$HERE/smart-rescue.sh" "$HERE/phoenix-pressure.sh" "$T/noprinc/scripts/"
cp "$(dirname "$HERE")/phoenix-models.json" "$T/noprinc/"
check "sin archivo de principios no se construye" 1 "$("$T/noprinc/scripts/smart-rescue.sh" WORKER "$T/task.md" "$REPO" >/dev/null 2>&1; echo $?)"
check "simulación sin carpeta temporal" 0 "$(TMPDIR=/no/existe PHOENIX_DRY_RUN=1 "$ROUTER" SCOUT "$T/task.md" "$REPO" >/dev/null 2>&1; echo $?)"
(export GIT_DIR="$REPO/.git" GIT_WORK_TREE="$REPO"; review >/dev/null)
check "GIT_DIR heredado no toca la carpeta real" rama "$(g symbolic-ref --short -q HEAD)"
check "autor mal escrito se niega" 1 "$(PHOENIX_AUTHOR=nadie review)"
# --- Gemini orquestador (worker dentro del worker)
GEMINI_ORCH=1 "$HERE/gemini-rescue.sh" gemini-4-neon xhigh hola >/dev/null 2>&1
check "orquestador Neon, sin effort" 1 "$(grep -c '^gemini-pro-orchestrator-neon$' "$T/args")"
check "  ...con Helium de worker" 1 "$(grep -c 'gemini-helium-high' "$T/args")"
"$HERE/gemini-rescue.sh" gemini-4-neon xhigh hola >/dev/null 2>&1
check "por defecto Neon orquesta" 1 "$(grep -c '^gemini-pro-orchestrator-neon$' "$T/args")"
GEMINI_ORCH=0 "$HERE/gemini-rescue.sh" gemini-4-neon xhigh hola >/dev/null 2>&1
check "GEMINI_ORCH=0, Neon directo" 1 "$(grep -c '^gemini-4-neon-xhigh$' "$T/args")"
GEMINI_ORCH=1 "$HERE/gemini-rescue.sh" gemini-helium high hola >/dev/null 2>&1
check "GEMINI_ORCH no toca otros modelos" 1 "$(grep -c '^gemini-helium-high$' "$T/args")"

# --- cuota: el proveedor que se quedó sin cuota se salta un rato
printf '#!/bin/sh\necho "Individual quota reached" >&2; exit 1\n' > "$T/bin/claude"
PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=0.8 PHOENIX_PRESSURE_GEMINI=0.8 review >/dev/null
check "sin cuota queda en enfriamiento" 1 "$(ls "$T/cool" 2>/dev/null | grep -c '^phoenix-cooldown-claude$')"
PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=0.8 PHOENIX_PRESSURE_GEMINI=0.8 review >/dev/null
check "proveedor en enfriamiento no se intenta" 0 "$(grep -c -- '-> claude:' "$T/err")"
printf '#!/bin/sh\necho "Individual quota reached" >&2; exit 1\n' > "$T/bin/codex"; cp "$T/bin/codex" "$T/bin/agy"
PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=0.8 PHOENIX_PRESSURE_GEMINI=0.8 review >/dev/null
PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=0.8 PHOENIX_PRESSURE_GEMINI=0.8 review >/dev/null
check "si todos están en enfriamiento, se intentan igual" 1 "$(grep -c -- '-> claude:' "$T/err")"
rm -rf "$T/cool"; saved; cp "$T/stub.bak" "$T/bin/agy"

# --- tope de rondas
rm -f "$REPO/.git/phoenix/"*
STUB=FAIL review >/dev/null; STUB=FAIL review >/dev/null
check "tercera ronda: tope, sale 4" 4 "$(review)"
check "  ...sin llamar al juez" 0 "$(grep -c 'Intentando' "$T/err")"
check "  ...y entrega los hallazgos" 1 "$(grep -c '^respuesta$' "$T/out")"
check "el Coach puede abrir otra ronda" 0 "$(PHOENIX_ROUNDS_RESET=1 review)"
check "el PASS borra el contador" 0 "$(ls "$REPO/.git/phoenix" | grep -c '^rounds-')"
g reset -q --hard "$HEAD_SHA"; rm -rf "$REPO/node_modules"

# --- orden adaptativo por proveedor (PHOENIX_DRY_RUN=1, sin gastar cuota)
dry_order() {
  PHOENIX_DRY_RUN=1 "$ROUTER" "$1" "$T/task.md" "$REPO" 2>"$T/qerr" \
    | sed -n 's/^  -> \([^:]*\):.*/\1/p' | paste -sd ',' -
}
DRY_EQ=$(PHOENIX_DRY_RUN=1 PHOENIX_PRESSURE_CLAUDE=0.2 PHOENIX_PRESSURE_CODEX=0.2 PHOENIX_PRESSURE_GEMINI=0.2 \
  "$ROUTER" BUILDER "$T/task.md" "$REPO" 2>"$T/qerr")
check "dry-run imprime TIER= y PRESSURE por proveedor" 1 "$(echo "$DRY_EQ" | grep -c '^TIER=BUILDER PRESSURE=claude:0.2,codex:0.2,gemini:0.2$')"
check "presiones iguales/bajas mantienen orden del tier" "gemini,codex,claude" "$(echo "$DRY_EQ" | sed -n 's/^  -> \([^:]*\):.*/\1/p' | paste -sd ',' -)"
check "gemini>=hard excluido en BUILDER" "codex,claude" \
  "$(PHOENIX_PRESSURE_CLAUDE=0.1 PHOENIX_PRESSURE_CODEX=0.1 PHOENIX_PRESSURE_GEMINI=1.8 dry_order BUILDER)"
check "si todos >=hard en BUILDER, se quedan todos" "gemini,codex,claude" \
  "$(PHOENIX_PRESSURE_CLAUDE=1.8 PHOENIX_PRESSURE_CODEX=1.8 PHOENIX_PRESSURE_GEMINI=1.8 dry_order BUILDER)"
check "1ro=0.9 vs 2do=0.1 (dif>W) sube el 2do al frente" "codex,gemini,claude" \
  "$(PHOENIX_PRESSURE_CLAUDE=0.5 PHOENIX_PRESSURE_CODEX=0.1 PHOENIX_PRESSURE_GEMINI=0.9 dry_order BUILDER)"
check "presión soft (1.2) manda al proveedor al final" "codex,claude,gemini" \
  "$(PHOENIX_PRESSURE_CLAUDE=0.2 PHOENIX_PRESSURE_CODEX=0.2 PHOENIX_PRESSURE_GEMINI=1.2 dry_order BUILDER)"
check "ARCHITECT con claude=2.0 NO excluye claude" "claude,gemini,codex" \
  "$(PHOENIX_PRESSURE_CLAUDE=2.0 PHOENIX_PRESSURE_CODEX=0.1 PHOENIX_PRESSURE_GEMINI=0.1 dry_order ARCHITECT)"
check "PHOENIX_PRESSURE legado sigue aplicando a claude" "gemini,codex" \
  "$(unset PHOENIX_PRESSURE_CLAUDE; PHOENIX_PRESSURE=1.8 PHOENIX_PRESSURE_CODEX=0.1 PHOENIX_PRESSURE_GEMINI=0.1 dry_order BUILDER)"
check "ledger registró intentos con salida" 1 "$([ -s "$T/ledger.tsv" ] && awk -F'\t' 'NF==4 && $1~/^[0-9]+$/ && $4~/^[0-9]+$/{ok=1} END{print ok+0}' "$T/ledger.tsv")"

# --- phoenix-pressure.sh por proveedor sobre HOME temporal (sin tocar ~/.claude/phoenix-usage.json real)
PHOME="$T/phome"
mkdir -p "$PHOME/.claude/cache" "$PHOME/.claude/scripts"
cp "$HERE/phoenix-pressure.sh" "$PHOME/.claude/scripts/phoenix-pressure.sh"
cp "$(dirname "$HERE")/phoenix-models.json" "$PHOME/.claude/"
PBIN="$PHOME/.claude/scripts/phoenix-pressure.sh"
pcall() { env -u PHOENIX_PRESSURE -u PHOENIX_PRESSURE_CLAUDE -u PHOENIX_PRESSURE_CODEX -u PHOENIX_PRESSURE_GEMINI -u PHOENIX_LEDGER HOME="$PHOME" "$PBIN" "$@" 2>"$T/perr"; }
P_DEF=$(pcall)
check "phoenix-pressure.sh sin arg imprime un número" 1 "$(awk -v v="$P_DEF" 'BEGIN{print (v ~ /^[0-9]+(\.[0-9]+)?$/) ? 1 : 0}')"
P_C50=$(pcall set codex 50)
check "set codex 50 guarda en phoenix-usage.json" 50 "$(jq -r '.codex.pct_used' "$PHOME/.claude/phoenix-usage.json" 2>/dev/null)"
check "set codex 50 devuelve presión > 0" 1 "$(awk -v v="$P_C50" 'BEGIN{print (v+0 > 0) ? 1 : 0}')"
pcall set claude 25 >/dev/null
check "set claude 25 conserva codex" "25 50" "$(jq -r '"\(.claude.pct_used) \(.codex.pct_used)"' "$PHOME/.claude/phoenix-usage.json" 2>/dev/null)"
pcall clear codex >/dev/null
check "clear codex borra sólo codex y conserva claude" "25 null" "$(jq -r '"\(.claude.pct_used) \(.codex // "null")"' "$PHOME/.claude/phoenix-usage.json" 2>/dev/null)"
check "clear codex borra caché codex" 0 "$([ -f "$PHOME/.claude/.phoenix-pressure.cache.codex" ] && echo 1 || echo 0)"
pcall clear >/dev/null
check "clear sin arg borra phoenix-usage.json" 0 "$([ -f "$PHOME/.claude/phoenix-usage.json" ] && echo 1 || echo 0)"
printf '{"pct_used": 60, "as_of": "2026-12-20T00:00:00Z"}\n' > "$PHOME/.claude/phoenix-usage.json"
P_CLAUDE_FLAT=$(pcall claude)
check "formato plano viejo aplica a claude (>0)" 1 "$(awk -v v="$P_CLAUDE_FLAT" 'BEGIN{print (v+0 > 0) ? 1 : 0}')"
P_CODEX_FLAT=$(pcall codex)
check "formato plano viejo no aplica a codex como override (usa neutral de claude)" "$P_CLAUDE_FLAT 1" "$P_CODEX_FLAT $(grep -c 'neutral de claude' "$T/perr")"
pcall clear >/dev/null
mkdir -p "$PHOME/.codex/sessions/2026/12/20"
NOW_TS=$(date +%s)
printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":50.0,"window_minutes":10080,"resets_at":%s}}}}\n' "$((NOW_TS + 302400))" \
  > "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
check "codex lee rate_limits semanal del rollout (~1.00)" "1.00" "$(pcall codex)"
rm -f "$PHOME/.claude/.phoenix-pressure.cache.codex"
printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":90.0,"window_minutes":10080,"resets_at":%s}}}}\n' "$((NOW_TS - 60))" \
  > "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
check "rollout vencido cae a ledger (0.00)" "0.00" "$(pcall codex)"
printf '%s\tgemini\tBUILDER\t240000000\n' "$NOW_TS" > "$PHOME/.claude/cache/phoenix-ledger.tsv"
rm -f "$PHOME/.claude/.phoenix-pressure.cache.gemini"
check "gemini calcula presión desde ledger local (>0)" 1 "$(awk -v v="$(pcall gemini)" 'BEGIN{print (v+0 > 0) ? 1 : 0}')"

# --- presión neutral para proveedores sin dato real
rm -f "$PHOME/.claude/cache/phoenix-ledger.tsv" "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
pcall clear >/dev/null
pcall_env() { env -u PHOENIX_PRESSURE -u PHOENIX_PRESSURE_CLAUDE -u PHOENIX_PRESSURE_CODEX -u PHOENIX_PRESSURE_GEMINI -u PHOENIX_LEDGER HOME="$PHOME" "$@" "$PBIN" gemini 2>"$T/perr"; }
check "gemini sin dato usa promedio neutral de claude y codex" "0.50 1" \
  "$(pcall_env PHOENIX_PRESSURE_CLAUDE=0.60 PHOENIX_PRESSURE_CODEX=0.40) $(grep -c 'neutral de claude,codex' "$T/perr")"
check "un override por entorno no queda en caché" 0.00 "$(pcall gemini)"
rm -f "$PHOME/.claude/.phoenix-pressure.cache.gemini"
printf '%s\tgemini\tBUILDER\t240000000\n' "$NOW_TS" > "$PHOME/.claude/cache/phoenix-ledger.tsv"
P_GLED=$(pcall_env PHOENIX_PRESSURE_CLAUDE=0.20 PHOENIX_PRESSURE_CODEX=0.40)
check "ledger de gemini por encima del neutral gana el ledger" "1 1" \
  "$(awk -v v="$P_GLED" 'BEGIN{print (v+0 > 0.30) ? 1 : 0}') $(grep -c 'ledger-local' "$T/perr")"
P_GOVR_BASE=$(pcall set gemini 10)
rm -f "$PHOME/.claude/.phoenix-pressure.cache.gemini"
P_GOVR=$(pcall_env PHOENIX_PRESSURE_CLAUDE=0.90 PHOENIX_PRESSURE_CODEX=0.80)
check "con override de gemini se usa el override tal cual" "$P_GOVR_BASE 1" \
  "$P_GOVR $(grep -c 'override /usage (10%)' "$T/perr")"
touch "$PHOME/.claude/.phoenix-pressure.cache" "$PHOME/.claude/.phoenix-pressure.cache.codex" "$PHOME/.claude/.phoenix-pressure.cache.gemini"
pcall set codex 50 >/dev/null
check "set de un proveedor borra cachés de los otros" 0 \
  "$(( $([ -f "$PHOME/.claude/.phoenix-pressure.cache" ] && echo 1 || echo 0) + $([ -f "$PHOME/.claude/.phoenix-pressure.cache.gemini" ] && echo 1 || echo 0) ))"
touch "$PHOME/.claude/.phoenix-pressure.cache" "$PHOME/.claude/.phoenix-pressure.cache.codex" "$PHOME/.claude/.phoenix-pressure.cache.gemini"
pcall clear codex >/dev/null
check "clear de un proveedor borra cachés de todos" 0 \
  "$(( $([ -f "$PHOME/.claude/.phoenix-pressure.cache" ] && echo 1 || echo 0) + $([ -f "$PHOME/.claude/.phoenix-pressure.cache.codex" ] && echo 1 || echo 0) + $([ -f "$PHOME/.claude/.phoenix-pressure.cache.gemini" ] && echo 1 || echo 0) ))"
rm -f "$PHOME/.claude/cache/phoenix-ledger.tsv"
pcall clear >/dev/null
P_EMPTY=$(pcall gemini)
check "sin dato real en ningún proveedor no cuelga ni recurre (0.00)" "0 0.00" "$? $P_EMPTY"

# --- hallazgos del juez (puntos 1-5)
# 1. claude con 0 tokens (sin transcripts ni override) devuelve 0.00, no cachea y no entra al promedio neutral
rm -f "$PHOME/.claude/.phoenix-pressure.cache" "$PHOME/.claude/.phoenix-pressure.cache.gemini" "$PHOME/.claude/cache/phoenix-ledger.tsv"
P_CLAUDE_N=$(env -u PHOENIX_PRESSURE -u PHOENIX_PRESSURE_CLAUDE -u PHOENIX_PRESSURE_CODEX -u PHOENIX_PRESSURE_GEMINI -u PHOENIX_LEDGER HOME="$PHOME" PHOENIX_PRESSURE_CODEX=0.80 "$PBIN" claude 2>"$T/perr")
check "claude sin transcripts devuelve 0.00 (no recibe neutral)" "0.00" "$P_CLAUDE_N"
check "claude sin transcripts no escribe caché" 0 "$([ -f "$PHOME/.claude/.phoenix-pressure.cache" ] && echo 1 || echo 0)"
check "claude sin transcripts no entra al neutral (gemini=codex=0.80)" "0.80 1" \
  "$(pcall_env PHOENIX_PRESSURE_CODEX=0.80) $(grep -c 'neutral de codex' "$T/perr")"

# 2. codex usa el ÚLTIMO evento rate_limits (primary o secondary semanal); si no tiene semanal vigente, cae al ledger
mkdir -p "$PHOME/.codex/sessions/2026/12/20"
{
  printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":10.0,"window_minutes":10080,"resets_at":%s}}}}\n' "$((NOW_TS + 302400))"
  printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":90.0,"window_minutes":300,"resets_at":%s},"secondary":{"used_percent":50.0,"window_minutes":10080,"resets_at":%s}}}}\n' "$((NOW_TS + 18000))" "$((NOW_TS + 302400))"
} > "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
check "codex lee ventana semanal en secondary del último rate_limits (~1.00)" "1.00" "$(pcall codex)"
{
  printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":50.0,"window_minutes":10080,"resets_at":%s}}}}\n' "$((NOW_TS + 302400))"
  printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":90.0,"window_minutes":300,"resets_at":%s}}}}\n' "$((NOW_TS + 18000))"
} > "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
check "si último rate_limits no tiene ventana semanal vigente cae al ledger" "0.00" "$(pcall codex)"

# 3. codex no lee ni escribe caché
rm -f "$PHOME/.claude/.phoenix-pressure.cache.codex"
printf '{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":50.0,"window_minutes":10080,"resets_at":%s}}}}\n' "$((NOW_TS + 302400))" \
  > "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
pcall codex >/dev/null
check "codex no escribe caché" 0 "$([ -f "$PHOME/.claude/.phoenix-pressure.cache.codex" ] && echo 1 || echo 0)"
rm -f "$PHOME/.codex/sessions/2026/12/20/rollout-test.jsonl"
echo "$NOW_TS 9.99" > "$PHOME/.claude/.phoenix-pressure.cache.codex"
check "codex no lee caché" "0.00" "$(pcall codex)"
rm -f "$PHOME/.claude/.phoenix-pressure.cache.codex"

# 4. phoenix-pressure.sh respeta PHOENIX_LEDGER
rm -f "$PHOME/.claude/.phoenix-pressure.cache.gemini" "$PHOME/.claude/cache/phoenix-ledger.tsv"
printf '%s\tgemini\tBUILDER\t240000000\n' "$NOW_TS" > "$T/custom-ledger.tsv"
check "phoenix-pressure.sh respeta PHOENIX_LEDGER" 1 \
  "$(awk -v v="$(pcall_env PHOENIX_LEDGER="$T/custom-ledger.tsv")" 'BEGIN{print (v+0 > 0) ? 1 : 0}')"

# 5. smart-rescue.sh registra en el ledger intentos con OUT no vacío aunque exit != 0
rm -f "$T/ledger-fail.tsv"
printf '#!/bin/sh\necho "salida parcial"\nexit 1\n' > "$T/bin/codex"
PHOENIX_LEDGER="$T/ledger-fail.tsv" review >/dev/null
check "ledger registra intento fallido con OUT no vacío" "codex 14" \
  "$(awk -F'\t' '$2=="codex"{print $2, $4}' "$T/ledger-fail.tsv" 2>/dev/null | head -n 1)"
saved

echo "fallos: $FAILS"; [ "$FAILS" -eq 0 ]
