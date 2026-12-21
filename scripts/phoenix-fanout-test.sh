#!/usr/bin/env bash
# Pruebas de phoenix-fanout.sh. Sin gastar cuota: los modelos son simulados.
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
FAN="$HERE/phoenix-fanout.sh"
unset PHOENIX_AUTHOR PHOENIX_BASE PHOENIX_DRY_RUN
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (quería $2, salió $3)"; FAILS=$((FAILS+1)); fi; }

# Stub: si el prompt es del juez, da veredicto; si no, "construye" un archivo con el nombre de su carpeta.
mkdir -p "$T/bin"
cat > "$T/bin/codex" <<'XEOF'
#!/bin/sh
printf '%s\n' "$@" >> "$STUB_DIR/args"
case "$*" in
  *"Commit a juzgar"*) echo "revisado"; echo "VERDICT: ${STUB:-PASS}" ;;
  *) echo hecho > "hecho-$(basename "$PWD").txt"; echo listo ;;
esac
XEOF
cp "$T/bin/codex" "$T/bin/claude"; cp "$T/bin/codex" "$T/bin/agy"; chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" STUB_DIR="$T" PHOENIX_DEPTH=0 PHOENIX_PRESSURE=0 PHOENIX_COOLDOWN_DIR="$T/cool" PHOENIX_WT_ROOT="$T/wt" PHOENIX_LEDGER="$T/ledger.tsv"

REPO="$T/repo"; mkdir "$REPO"; git init -q -b main "$REPO"
g() { git -C "$REPO" "$@"; }
g config user.name t; g config user.email t@t.test
echo a > "$REPO/a.txt"; g add -A; g commit -qm base
mkdir "$T/tareas"; echo "R1: crea hecho-uno.txt" > "$T/tareas/uno.md"; echo "R1: crea hecho-dos.txt" > "$T/tareas/dos.md"

check "dos tareas en paralelo: todas PASS" 0 "$("$FAN" "$T/tareas" "$REPO" >"$T/out" 2>&1; echo $?)"
check "cada una en su rama" 2 "$(g branch --list 'px/*' | wc -l | tr -d ' ')"
check "cada una en su worktree" "hecho-uno.txt hecho-dos.txt" "$(basename "$(ls "$T/wt/uno/"hecho-*)") $(basename "$(ls "$T/wt/dos/"hecho-*)")"
check "la carpeta real no se tocó" "" "$(g status --porcelain)"
check "el juez recibió la tarea como contrato" 1 "$(grep -q 'R1: crea hecho-uno.txt' "$T/args" && echo 1 || echo 0)"
check "integra y pasa el juez final" 0 "$("$FAN" --integrate "$T/tareas" "$REPO" >"$T/out" 2>&1; echo $?)"
check "el trabajo de ambas quedó junto" 2 "$(ls "$REPO" | grep -c '^hecho-')"

echo "R1: crea hecho-tres.txt" > "$T/tareas/tres.md"
check "una tarea con FAIL: sale 3" 3 "$(STUB=FAIL "$FAN" "$T/tareas" "$REPO" >"$T/out" 2>&1; echo $?)"
check "  ...queda FAIL con hallazgos" "FAIL 1" "$(cat "$REPO/.git/phoenix/fanout/tres.status") $(grep -c revisado "$REPO/.git/phoenix/fanout/tres.findings")"
check "  ...y las que ya tenían PASS no se repiten" 2 "$(grep -c PASS "$T/out")"
check "no se integra con una tarea en FAIL" 1 "$("$FAN" --integrate "$T/tareas" "$REPO" >/dev/null 2>&1; echo $?)"
echo "usa otro enfoque" > "$T/tareas/tres.coach"; : > "$T/args"
check "tras la nota del Coach, pasa" 0 "$("$FAN" "$T/tareas" "$REPO" >"$T/out" 2>&1; echo $?)"
check "  ...la nota y los hallazgos llegaron al constructor" "1 1" "$(grep -q 'Nota del Coach' "$T/args" && echo 1 || echo 0) $(grep -q 'Hallazgos del juez' "$T/args" && echo 1 || echo 0)"

echo "fallos: $FAILS"; [ "$FAILS" -eq 0 ]
