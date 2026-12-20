#!/usr/bin/env bash
# Pruebas del router Phoenix. Sin gastar cuota: los modelos son simulados. La compuerta: phoenix-gate-test.sh
set -u
# Se prueban los scripts que están JUNTO a esta prueba, no los instalados.
HERE=$(cd "$(dirname "$0")" && pwd -P)
ROUTER="$HERE/smart-rescue.sh"
unset PHOENIX_AUTHOR PHOENIX_BASE PHOENIX_DRY_RUN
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
export PATH="$T/bin:$PATH" STUB_DIR="$T" PHOENIX_DEPTH=0 PHOENIX_PRESSURE=0 PHOENIX_COOLDOWN_DIR="$T/cool"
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
check "mismo proveedor que el autor puede juzgar (proceso fresco)" 0 "$(review)"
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
STUB_TOUCH="$REPO/suelto" "$ROUTER" WORKER "$T/task.md" "$REPO" >/dev/null 2>&1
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
mkdir -p "$T/home/.claude/scripts"; cp "$HOME/.claude/phoenix-models.json" "$T/home/.claude/"
check "sin archivo de principios no se construye" 1 "$(HOME="$T/home" "$ROUTER" WORKER "$T/task.md" "$REPO" >/dev/null 2>&1; echo $?)"
check "simulación sin carpeta temporal" 0 "$(TMPDIR=/no/existe PHOENIX_DRY_RUN=1 "$ROUTER" SCOUT "$T/task.md" "$REPO" >/dev/null 2>&1; echo $?)"
(export GIT_DIR="$REPO/.git" GIT_WORK_TREE="$REPO"; review >/dev/null)
check "GIT_DIR heredado no toca la carpeta real" rama "$(g symbolic-ref --short -q HEAD)"
check "autor mal escrito se niega" 1 "$(PHOENIX_AUTHOR=nadie review)"
# --- Gemini orquestador (worker dentro del worker)
GEMINI_ORCH=1 "$HERE/gemini-rescue.sh" gemini-4-neon xhigh hola >/dev/null 2>&1
check "orquestador Neon, sin effort" 1 "$(grep -c '^gemini-pro-orchestrator-neon$' "$T/args")"
check "  ...con Helium de worker" 1 "$(grep -c 'gemini-helium-high' "$T/args")"
"$HERE/gemini-rescue.sh" gemini-4-neon xhigh hola >/dev/null 2>&1
check "sin GEMINI_ORCH, Neon directo" 1 "$(grep -c '^gemini-4-neon-xhigh$' "$T/args")"
GEMINI_ORCH=1 "$HERE/gemini-rescue.sh" gemini-helium high hola >/dev/null 2>&1
check "GEMINI_ORCH no toca otros modelos" 1 "$(grep -c '^gemini-helium-high$' "$T/args")"

# --- cuota: el proveedor que se quedó sin cuota se salta un rato
printf '#!/bin/sh\necho "Individual quota reached" >&2; exit 1\n' > "$T/bin/claude"
review >/dev/null
check "sin cuota queda en enfriamiento" 1 "$(ls "$T/cool" 2>/dev/null | grep -c '^phoenix-cooldown-claude$')"
review >/dev/null
check "proveedor en enfriamiento no se intenta" 0 "$(grep -c -- '-> claude:' "$T/err")"
printf '#!/bin/sh\necho "Individual quota reached" >&2; exit 1\n' > "$T/bin/codex"; cp "$T/bin/codex" "$T/bin/agy"
review >/dev/null; review >/dev/null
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

echo "fallos: $FAILS"; [ "$FAILS" -eq 0 ]
