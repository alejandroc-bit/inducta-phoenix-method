#!/usr/bin/env bash
# Pruebas de install.sh, uninstall.sh y arranque básico del router sin red ni cuota.
# Compatible con Bash 3.2 (macOS) y Linux. Usa únicamente HOME y CLAUDE_HOME temporales.
set -u

REPO=$(cd "$(dirname "$0")" && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/phoenix-install-test.XXXXXX")
trap 'rm -rf "$T"' EXIT

unset PHOENIX_DEPTH PHOENIX_AUTHOR PHOENIX_BASE PHOENIX_DRY_RUN PHOENIX_PRESSURE PHOENIX_PRESSURE_CLAUDE PHOENIX_PRESSURE_CODEX PHOENIX_PRESSURE_GEMINI

FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (quería $2, salió $3)"; FAILS=$((FAILS+1)); fi; }

link_bin() {
  local dst="$1"
  shift
  mkdir -p "$dst"
  local cmd target
  for cmd in "$@"; do
    target=$(type -P "$cmd" 2>/dev/null || true)
    if [ -z "$target" ]; then
      for dir in /bin /usr/bin /usr/local/bin /opt/homebrew/bin; do
        if [ -x "$dir/$cmd" ]; then
          target="$dir/$cmd"
          break
        fi
      done
    fi
    if [ -n "$target" ]; then
      ln -sf "$target" "$dst/$cmd"
    fi
  done
}

count_backups() {
  local dir="$1"
  local pattern="${2:-*.bak-*}"
  local n=0
  if [ -d "$dir" ]; then
    n=$(find "$dir" -name "$pattern" | wc -l | tr -d ' ')
  fi
  echo "$n"
}

BEGIN_MARK="<!-- INDUCTA-PHOENIX:BEGIN -->"
END_MARK="<!-- INDUCTA-PHOENIX:END -->"

# 1. Dependencia faltante (jq)
NOJQ_BIN="$T/bin-no-jq"
link_bin "$NOJQ_BIN" bash sh git rsync cat dirname pwd grep awk sed cmp cp mv rm mkdir mktemp date printf tr wc head tail chmod find env ls
NOJQ_DEST="$T/nojq/.claude"
NOJQ_RC=0
PATH="$NOJQ_BIN" HOME="$T/nojq" CLAUDE_HOME="$NOJQ_DEST" /bin/bash "$REPO/install.sh" >"$T/nojq.out" 2>"$T/nojq.err" || NOJQ_RC=$?
check "1. falta jq: exit 1" "1" "$NOJQ_RC"
grep -q "jq" "$T/nojq.err" && NOJQ_MSG=1 || NOJQ_MSG=0
check "1. falta jq: stderr nombra jq" "1" "$NOJQ_MSG"
[ ! -e "$NOJQ_DEST" ] && NOJQ_CLEAN=1 || NOJQ_CLEAN=0
check "1. falta jq: no crea CLAUDE_HOME" "1" "$NOJQ_CLEAN"

# 2. --dry-run no escribe nada
DRY1_DEST="$T/dry/.claude"
DRY1_RC=0
HOME="$T/dry" CLAUDE_HOME="$DRY1_DEST" /bin/bash "$REPO/install.sh" --dry-run >"$T/dry1.out" 2>"$T/dry1.err" || DRY1_RC=$?
check "2. dry-run sin destino: exit 0" "0" "$DRY1_RC"
[ ! -e "$DRY1_DEST" ] && DRY1_CLEAN=1 || DRY1_CLEAN=0
check "2. dry-run sin destino: no crea directorio" "1" "$DRY1_CLEAN"

DRY2_DEST="$T/dry2/.claude"
HOME="$T/dry2" CLAUDE_HOME="$DRY2_DEST" /bin/bash "$REPO/install.sh" >/dev/null 2>&1
jq '.version = "custom"' "$DRY2_DEST/phoenix-models.json" > "$T/dry2-models.json"
mv "$T/dry2-models.json" "$DRY2_DEST/phoenix-models.json"
DRY2_BAK_BEFORE=$(count_backups "$DRY2_DEST")
DRY2_RC=0
HOME="$T/dry2" CLAUDE_HOME="$DRY2_DEST" /bin/bash "$REPO/install.sh" --dry-run >"$T/dry2.out" 2>"$T/dry2.err" || DRY2_RC=$?
check "2. dry-run con models editado: exit 0" "0" "$DRY2_RC"
[ ! -e "$DRY2_DEST/phoenix-models.json.nuevo" ] && DRY2_NONUEVO=1 || DRY2_NONUEVO=0
check "2. dry-run con models editado: no crea .nuevo" "1" "$DRY2_NONUEVO"
DRY2_BAK_AFTER=$(count_backups "$DRY2_DEST")
check "2. dry-run con models editado: no crea respaldos" "$DRY2_BAK_BEFORE" "$DRY2_BAK_AFTER"
DRY2_VER=$(jq -r '.version' "$DRY2_DEST/phoenix-models.json")
check "2. dry-run con models editado: conserva versión custom" "custom" "$DRY2_VER"

# 3. Instalación limpia
CLEAN_HOME="$T/clean"
CLEAN_DEST="$CLEAN_HOME/.claude"
CLEAN_RC=0
HOME="$CLEAN_HOME" CLAUDE_HOME="$CLEAN_DEST" /bin/bash "$REPO/install.sh" >"$T/clean.out" 2>"$T/clean.err" || CLEAN_RC=$?
check "3. instalación limpia: exit 0" "0" "$CLEAN_RC"

ALL_MANIFEST=1
REMINDER_IN_MANIFEST=0
while IFS= read -r rel || [ -n "$rel" ]; do
  [ -z "$rel" ] && continue
  if [ "$rel" = "scripts/phoenix-reminder.sh" ]; then
    REMINDER_IN_MANIFEST=1
  fi
  if [ ! -e "$CLEAN_DEST/$rel" ]; then
    ALL_MANIFEST=0
  fi
done < "$REPO/MANIFEST"
check "3. instalación limpia: phoenix-reminder.sh en MANIFEST" "1" "$REMINDER_IN_MANIFEST"
check "3. instalación limpia: todos los archivos de MANIFEST existen" "1" "$ALL_MANIFEST"

jq -e '.' "$CLEAN_DEST/settings.json" >/dev/null 2>&1 && CLEAN_JSON_OK=1 || CLEAN_JSON_OK=0
check "3. instalación limpia: settings.json válido" "1" "$CLEAN_JSON_OK"

CLEAN_REM_CMD=$(jq -r '[.hooks.UserPromptSubmit[]?.hooks[]? | select((.command // "") | contains("phoenix-reminder.sh")) | .command] | first // ""' "$CLEAN_DEST/settings.json")
CLEAN_GUARD_CMD=$(jq -r '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select((.command // "") | contains("phoenix-gh-guard.sh")) | .command] | first // ""' "$CLEAN_DEST/settings.json")
case "$CLEAN_REM_CMD" in *"$CLEAN_DEST/scripts/phoenix-reminder.sh"*) CLEAN_REM_PATH=1 ;; *) CLEAN_REM_PATH=0 ;; esac
case "$CLEAN_GUARD_CMD" in *"$CLEAN_DEST/scripts/phoenix-gh-guard.sh"*) CLEAN_GUARD_PATH=1 ;; *) CLEAN_GUARD_PATH=0 ;; esac
check "3. instalación limpia: hook UserPromptSubmit apunta a DEST" "1" "$CLEAN_REM_PATH"
check "3. instalación limpia: hook PreToolUse Bash apunta a DEST" "1" "$CLEAN_GUARD_PATH"

REM_OUT=$(sh -c "$CLEAN_REM_CMD" 2>/dev/null || true)
printf '%s' "$REM_OUT" | jq -e '.hookSpecificOutput.additionalContext | (contains("[INDUCTA-PHOENIX]") and contains("Coach") and (contains("Opus") | not))' >/dev/null 2>&1 && REM_JSON_OK=1 || REM_JSON_OK=0
check "3. instalación limpia: comando UserPromptSubmit da JSON con Coach y sin Opus" "1" "$REM_JSON_OK"

CLEAN_MD="$CLEAN_DEST/CLAUDE.md"
grep -Fq "$BEGIN_MARK" "$CLEAN_MD" && grep -Fq "$END_MARK" "$CLEAN_MD" && CLEAN_MARKS_OK=1 || CLEAN_MARKS_OK=0
check "3. instalación limpia: CLAUDE.md tiene marcadores BEGIN/END" "1" "$CLEAN_MARKS_OK"
awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
  $0 == b { inside=1; next }
  $0 == e { inside=0; next }
  inside { print }
' "$CLEAN_MD" > "$T/clean-block.md"
cmp -s "$REPO/docs/CLAUDE-global-block.md" "$T/clean-block.md" && CLEAN_BLOCK_OK=1 || CLEAN_BLOCK_OK=0
check "3. instalación limpia: contenido del bloque coincide con docs/CLAUDE-global-block.md" "1" "$CLEAN_BLOCK_OK"
grep -qi 'alejandro' "$CLEAN_MD" && CLEAN_NO_PERS=0 || CLEAN_NO_PERS=1
check "3. instalación limpia: CLAUDE.md sin menciones personales" "1" "$CLEAN_NO_PERS"

# 4. Idempotencia
IDEMP_RC=0
HOME="$CLEAN_HOME" CLAUDE_HOME="$CLEAN_DEST" /bin/bash "$REPO/install.sh" >"$T/idemp.out" 2>"$T/idemp.err" || IDEMP_RC=$?
check "4. idempotencia: exit 0" "0" "$IDEMP_RC"
IDEMP_BAKS=$(count_backups "$CLEAN_DEST")
check "4. idempotencia: 0 archivos *.bak-*" "0" "$IDEMP_BAKS"
IDEMP_REM_CNT=$(jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select((.command // "") | contains("phoenix-reminder.sh"))] | length' "$CLEAN_DEST/settings.json")
IDEMP_GUARD_CNT=$(jq '[.hooks.PreToolUse[]?.hooks[]? | select((.command // "") | contains("phoenix-gh-guard.sh"))] | length' "$CLEAN_DEST/settings.json")
check "4. idempotencia: exactamente 1 phoenix-reminder.sh" "1" "$IDEMP_REM_CNT"
check "4. idempotencia: exactamente 1 phoenix-gh-guard.sh" "1" "$IDEMP_GUARD_CNT"
IDEMP_BEGIN_CNT=$(grep -Fxc "$BEGIN_MARK" "$CLEAN_MD" || true)
IDEMP_END_CNT=$(grep -Fxc "$END_MARK" "$CLEAN_MD" || true)
check "4. idempotencia: exactamente 1 BEGIN" "1" "$IDEMP_BEGIN_CNT"
check "4. idempotencia: exactamente 1 END" "1" "$IDEMP_END_CNT"

# 5. $DEST con espacios
SPACE_HOME="$T/mi carpeta"
SPACE_DEST="$SPACE_HOME/.claude"
SPACE_RC=0
HOME="$SPACE_HOME" CLAUDE_HOME="$SPACE_DEST" /bin/bash "$REPO/install.sh" >"$T/space.out" 2>"$T/space.err" || SPACE_RC=$?
check "5. destino con espacios: exit 0" "0" "$SPACE_RC"
SPACE_REM_CMD=$(jq -r '[.hooks.UserPromptSubmit[]?.hooks[]? | select((.command // "") | contains("phoenix-reminder.sh")) | .command] | first // ""' "$SPACE_DEST/settings.json")
SPACE_REM_OUT=$(sh -c "$SPACE_REM_CMD" 2>/dev/null || true)
printf '%s' "$SPACE_REM_OUT" | jq -e '.hookSpecificOutput.additionalContext | contains("[INDUCTA-PHOENIX]")' >/dev/null 2>&1 && SPACE_REM_OK=1 || SPACE_REM_OK=0
check "5. destino con espacios: UserPromptSubmit ejecuta vía sh -c" "1" "$SPACE_REM_OK"
SPACE_GUARD_CMD=$(jq -r '[.hooks.PreToolUse[]?.hooks[]? | select((.command // "") | contains("phoenix-gh-guard.sh")) | .command] | first // ""' "$SPACE_DEST/settings.json")
SPACE_GUARD_RC=0
printf '{"tool_name":"Bash","tool_input":{"command":"echo ok"},"cwd":"%s"}\n' "$T" | sh -c "$SPACE_GUARD_CMD" >/dev/null 2>&1 || SPACE_GUARD_RC=$?
check "5. destino con espacios: PreToolUse ejecuta con JSON inocuo exit 0" "0" "$SPACE_GUARD_RC"
SPACE_RC2=0
HOME="$SPACE_HOME" CLAUDE_HOME="$SPACE_DEST" /bin/bash "$REPO/install.sh" >/dev/null 2>&1 || SPACE_RC2=$?
check "5. destino con espacios: 2a corrida exit 0" "0" "$SPACE_RC2"
SPACE_BAKS=$(count_backups "$SPACE_DEST")
check "5. destino con espacios: 2a corrida sin *.bak-*" "0" "$SPACE_BAKS"

# 6. Hooks ajenos preservados + reemplazo de recordatorio inline antiguo + JSON inválido
MERGE_HOME="$T/merge"
MERGE_DEST="$MERGE_HOME/.claude"
mkdir -p "$MERGE_DEST"
cat > "$MERGE_DEST/settings.json" <<'EOF'
{
  "theme": "dark",
  "hooks": {
    "UserPromptSubmit": [
      {
        "hooks": [
          {"type": "command", "command": "/usr/bin/true ajeno-submit"}
        ]
      },
      {
        "hooks": [
          {"type": "command", "command": "echo '[INDUCTA-PHOENIX] Eres el Coach (Opus)...'"}
        ]
      }
    ],
    "PreToolUse": [
      {
        "matcher": ".",
        "hooks": [
          {"type": "command", "command": "/usr/bin/true ajeno-pre"}
        ]
      }
    ],
    "PostToolUse": [
      {
        "hooks": [
          {"type": "command", "command": "/usr/bin/true ajeno-post"}
        ]
      }
    ]
  }
}
EOF
MERGE_RC=0
HOME="$MERGE_HOME" CLAUDE_HOME="$MERGE_DEST" /bin/bash "$REPO/install.sh" >"$T/merge.out" 2>"$T/merge.err" || MERGE_RC=$?
check "6. merge settings: exit 0" "0" "$MERGE_RC"
MERGE_THEME=$(jq -r '.theme' "$MERGE_DEST/settings.json")
check "6. merge settings: preserva theme=dark" "dark" "$MERGE_THEME"
MERGE_AJENO_SUB=$(jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select(.command == "/usr/bin/true ajeno-submit")] | length' "$MERGE_DEST/settings.json")
MERGE_AJENO_PRE=$(jq '[.hooks.PreToolUse[]? | select(.matcher == ".") | .hooks[]? | select(.command == "/usr/bin/true ajeno-pre")] | length' "$MERGE_DEST/settings.json")
MERGE_AJENO_POST=$(jq '[.hooks.PostToolUse[]?.hooks[]? | select(.command == "/usr/bin/true ajeno-post")] | length' "$MERGE_DEST/settings.json")
check "6. merge settings: preserva hook ajeno UserPromptSubmit" "1" "$MERGE_AJENO_SUB"
check "6. merge settings: preserva hook ajeno PreToolUse" "1" "$MERGE_AJENO_PRE"
check "6. merge settings: preserva hook ajeno PostToolUse" "1" "$MERGE_AJENO_POST"
MERGE_REM_CNT=$(jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select((.command // "") | contains("phoenix-reminder.sh"))] | length' "$MERGE_DEST/settings.json")
MERGE_OLD_CNT=$(jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select((.command // "") | (contains("INDUCTA-PHOENIX") or contains("Opus")))] | length' "$MERGE_DEST/settings.json")
MERGE_GUARD_CNT=$(jq '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[]? | select((.command // "") | contains("phoenix-gh-guard.sh"))] | length' "$MERGE_DEST/settings.json")
check "6. merge settings: reemplaza inline por 1 phoenix-reminder.sh" "1" "$MERGE_REM_CNT"
check "6. merge settings: no deja inline antiguo ni Opus" "0" "$MERGE_OLD_CNT"
check "6. merge settings: añade phoenix-gh-guard.sh con matcher Bash" "1" "$MERGE_GUARD_CNT"
MERGE_SET_BAKS=$(count_backups "$MERGE_DEST" "settings.json.bak-*")
[ "$MERGE_SET_BAKS" -ge 1 ] && MERGE_HAS_BAK=1 || MERGE_HAS_BAK=0
check "6. merge settings: crea respaldo de settings.json" "1" "$MERGE_HAS_BAK"

BAD_HOME="$T/bad"
BAD_DEST="$BAD_HOME/.claude"
mkdir -p "$BAD_DEST"
printf '%s' '{ roto' > "$BAD_DEST/settings.json"
BAD_RC=0
HOME="$BAD_HOME" CLAUDE_HOME="$BAD_DEST" /bin/bash "$REPO/install.sh" >"$T/bad.out" 2>"$T/bad.err" || BAD_RC=$?
[ "$BAD_RC" -ne 0 ] && BAD_NONZERO=1 || BAD_NONZERO=0
check "6. settings.json inválido: exit != 0" "1" "$BAD_NONZERO"
BAD_CONTENT=$(cat "$BAD_DEST/settings.json")
check "6. settings.json inválido: archivo intacto" "{ roto" "$BAD_CONTENT"

# 7. Casos de CLAUDE.md
MD1_HOME="$T/md1"
MD1_DEST="$MD1_HOME/.claude"
mkdir -p "$MD1_DEST"
printf '# Mis notas previas\nNo borrar esta línea.\n' > "$MD1_DEST/CLAUDE.md"
HOME="$MD1_HOME" CLAUDE_HOME="$MD1_DEST" /bin/bash "$REPO/install.sh" >/dev/null 2>&1
grep -Fq "No borrar esta línea." "$MD1_DEST/CLAUDE.md" && MD1_KEEP1=1 || MD1_KEEP1=0
grep -Fq "$BEGIN_MARK" "$MD1_DEST/CLAUDE.md" && grep -Fq "$END_MARK" "$MD1_DEST/CLAUDE.md" && MD1_MARK1=1 || MD1_MARK1=0
check "7. CLAUDE.md preserva contenido ajeno al insertar" "1" "$MD1_KEEP1"
check "7. CLAUDE.md añade marcadores" "1" "$MD1_MARK1"
MD1_BAK1=$(count_backups "$MD1_DEST" "CLAUDE.md.bak-*")
[ "$MD1_BAK1" -ge 1 ] && MD1_BAK1_OK=1 || MD1_BAK1_OK=0
check "7. CLAUDE.md crea respaldo al insertar" "1" "$MD1_BAK1_OK"

awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
  $0 == b { print; print "TEXTO VIEJO"; skip=1; next }
  $0 == e { skip=0; print; next }
  !skip { print }
' "$MD1_DEST/CLAUDE.md" > "$T/md1-edited.md"
mv "$T/md1-edited.md" "$MD1_DEST/CLAUDE.md"
MD1_BAK_BEFORE=$(count_backups "$MD1_DEST" "CLAUDE.md.bak-*")
HOME="$MD1_HOME" CLAUDE_HOME="$MD1_DEST" /bin/bash "$REPO/install.sh" >/dev/null 2>&1
MD1_BAK_AFTER=$(count_backups "$MD1_DEST" "CLAUDE.md.bak-*")
grep -Fq "No borrar esta línea." "$MD1_DEST/CLAUDE.md" && MD1_KEEP2=1 || MD1_KEEP2=0
grep -Fq "TEXTO VIEJO" "$MD1_DEST/CLAUDE.md" && MD1_REPL=0 || MD1_REPL=1
check "7. CLAUDE.md actualiza bloque y preserva ajeno" "1" "$MD1_KEEP2"
check "7. CLAUDE.md reemplaza texto viejo del bloque" "1" "$MD1_REPL"
[ "$MD1_BAK_AFTER" -gt "$MD1_BAK_BEFORE" ] && MD1_BAK2_OK=1 || MD1_BAK2_OK=0
check "7. CLAUDE.md crea respaldo al actualizar bloque" "1" "$MD1_BAK2_OK"

MD2_HOME="$T/md2"
MD2_DEST="$MD2_HOME/.claude"
mkdir -p "$MD2_DEST"
cat > "$MD2_DEST/CLAUDE.md" <<'EOF'
# Notas propias
# Orquestación Multi-Modelo: Inducta Phoenix
Contenido manual sin marcadores.
EOF
cp "$MD2_DEST/CLAUDE.md" "$T/md2-orig.md"
HOME="$MD2_HOME" CLAUDE_HOME="$MD2_DEST" /bin/bash "$REPO/install.sh" >"$T/md2.out" 2>"$T/md2.err"
cmp -s "$T/md2-orig.md" "$MD2_DEST/CLAUDE.md" && MD2_UNTOUCHED=1 || MD2_UNTOUCHED=0
MD2_HEAD_CNT=$(grep -Fc "# Orquestación Multi-Modelo: Inducta Phoenix" "$MD2_DEST/CLAUDE.md" || true)
grep -qi "AVISO" "$T/md2.out" && MD2_WARN=1 || MD2_WARN=0
check "7. CLAUDE.md encabezado sin marcadores: no modifica archivo" "1" "$MD2_UNTOUCHED"
check "7. CLAUDE.md encabezado sin marcadores: no duplica encabezado" "1" "$MD2_HEAD_CNT"
check "7. CLAUDE.md encabezado sin marcadores: emite aviso" "1" "$MD2_WARN"

MD3_HOME="$T/md3"
MD3_DEST="$MD3_HOME/.claude"
mkdir -p "$MD3_DEST"
printf 'Previo\n%s\nIncompleto sin cierre\n' "$BEGIN_MARK" > "$MD3_DEST/CLAUDE.md"
cp "$MD3_DEST/CLAUDE.md" "$T/md3-orig.md"
HOME="$MD3_HOME" CLAUDE_HOME="$MD3_DEST" /bin/bash "$REPO/install.sh" >"$T/md3.out" 2>"$T/md3.err"
cmp -s "$T/md3-orig.md" "$MD3_DEST/CLAUDE.md" && MD3_UNTOUCHED=1 || MD3_UNTOUCHED=0
grep -qi "AVISO" "$T/md3.out" && MD3_WARN=1 || MD3_WARN=0
check "7. CLAUDE.md marcadores incompletos: no toca archivo" "1" "$MD3_UNTOUCHED"
check "7. CLAUDE.md marcadores incompletos: emite aviso" "1" "$MD3_WARN"

# 8. phoenix-models.json editado preservado + --force-models
MOD_HOME="$T/models"
MOD_DEST="$MOD_HOME/.claude"
HOME="$MOD_HOME" CLAUDE_HOME="$MOD_DEST" /bin/bash "$REPO/install.sh" >/dev/null 2>&1
jq '.version = "custom"' "$MOD_DEST/phoenix-models.json" > "$T/mod-custom.json"
mv "$T/mod-custom.json" "$MOD_DEST/phoenix-models.json"
HOME="$MOD_HOME" CLAUDE_HOME="$MOD_DEST" /bin/bash "$REPO/install.sh" >"$T/mod.out" 2>"$T/mod.err"
MOD_VER=$(jq -r '.version' "$MOD_DEST/phoenix-models.json")
check "8. models editado: conserva versión custom" "custom" "$MOD_VER"
cmp -s "$REPO/phoenix-models.json" "$MOD_DEST/phoenix-models.json.nuevo" && MOD_NUEVO_OK=1 || MOD_NUEVO_OK=0
check "8. models editado: .nuevo igual al repo" "1" "$MOD_NUEVO_OK"
grep -qi "AVISO" "$T/mod.out" && MOD_WARN=1 || MOD_WARN=0
check "8. models editado: emite aviso" "1" "$MOD_WARN"

HOME="$MOD_HOME" CLAUDE_HOME="$MOD_DEST" /bin/bash "$REPO/install.sh" --force-models >/dev/null 2>&1
cmp -s "$REPO/phoenix-models.json" "$MOD_DEST/phoenix-models.json" && MOD_FORCE_OK=1 || MOD_FORCE_OK=0
check "8. --force-models: sobrescribe con versión del repo" "1" "$MOD_FORCE_OK"
MOD_BAK_CUSTOM=0
for bf in "$MOD_DEST"/phoenix-models.json.bak-*; do
  [ -f "$bf" ] || continue
  if [ "$(jq -r '.version' "$bf" 2>/dev/null || true)" = "custom" ]; then
    MOD_BAK_CUSTOM=1
  fi
done
check "8. --force-models: respaldo conserva versión custom" "1" "$MOD_BAK_CUSTOM"

# 9. uninstall.sh sobre $T/merge/.claude
printf '# Regla ajena\nConservar esto.\n' > "$MERGE_DEST/CLAUDE.md"
HOME="$MERGE_HOME" CLAUDE_HOME="$MERGE_DEST" /bin/bash "$REPO/install.sh" >/dev/null 2>&1
UN_SET_BAK_BEFORE=$(count_backups "$MERGE_DEST" "settings.json.bak-*")
UN_MD_BAK_BEFORE=$(count_backups "$MERGE_DEST" "CLAUDE.md.bak-*")
UN_RC=0
HOME="$MERGE_HOME" CLAUDE_HOME="$MERGE_DEST" /bin/bash "$REPO/uninstall.sh" >"$T/un.out" 2>"$T/un.err" || UN_RC=$?
check "9. uninstall: exit 0" "0" "$UN_RC"

UN_THEME=$(jq -r '.theme' "$MERGE_DEST/settings.json")
UN_AJENO_SUB=$(jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select(.command == "/usr/bin/true ajeno-submit")] | length' "$MERGE_DEST/settings.json")
UN_AJENO_PRE=$(jq '[.hooks.PreToolUse[]? | select(.matcher == ".") | .hooks[]? | select(.command == "/usr/bin/true ajeno-pre")] | length' "$MERGE_DEST/settings.json")
UN_AJENO_POST=$(jq '[.hooks.PostToolUse[]?.hooks[]? | select(.command == "/usr/bin/true ajeno-post")] | length' "$MERGE_DEST/settings.json")
UN_REM_CNT=$(jq '[.hooks.UserPromptSubmit[]?.hooks[]? | select((.command // "") | contains("phoenix-reminder.sh"))] | length' "$MERGE_DEST/settings.json")
UN_GUARD_CNT=$(jq '[.hooks.PreToolUse[]?.hooks[]? | select((.command // "") | contains("phoenix-gh-guard.sh"))] | length' "$MERGE_DEST/settings.json")
check "9. uninstall: quita phoenix-reminder.sh" "0" "$UN_REM_CNT"
check "9. uninstall: quita phoenix-gh-guard.sh" "0" "$UN_GUARD_CNT"
check "9. uninstall: preserva theme=dark" "dark" "$UN_THEME"
check "9. uninstall: preserva hook ajeno UserPromptSubmit" "1" "$UN_AJENO_SUB"
check "9. uninstall: preserva hook ajeno PreToolUse" "1" "$UN_AJENO_PRE"
check "9. uninstall: preserva hook ajeno PostToolUse" "1" "$UN_AJENO_POST"

UN_SET_BAK_AFTER=$(count_backups "$MERGE_DEST" "settings.json.bak-*")
[ "$UN_SET_BAK_AFTER" -gt "$UN_SET_BAK_BEFORE" ] && UN_SET_BAK_OK=1 || UN_SET_BAK_OK=0
check "9. uninstall: crea respaldo de settings.json" "1" "$UN_SET_BAK_OK"

grep -Fq "Conservar esto." "$MERGE_DEST/CLAUDE.md" && UN_MD_KEEP=1 || UN_MD_KEEP=0
grep -Fq "$BEGIN_MARK" "$MERGE_DEST/CLAUDE.md" && UN_MD_REMOVED=0 || UN_MD_REMOVED=1
UN_MD_BAK_AFTER=$(count_backups "$MERGE_DEST" "CLAUDE.md.bak-*")
[ "$UN_MD_BAK_AFTER" -gt "$UN_MD_BAK_BEFORE" ] && UN_MD_BAK_OK=1 || UN_MD_BAK_OK=0
check "9. uninstall: quita bloque de CLAUDE.md" "1" "$UN_MD_REMOVED"
check "9. uninstall: preserva contenido ajeno en CLAUDE.md" "1" "$UN_MD_KEEP"
check "9. uninstall: crea respaldo de CLAUDE.md" "1" "$UN_MD_BAK_OK"

UN_FILES_KEPT=1
UN_FILES_LISTED=1
while IFS= read -r rel || [ -n "$rel" ]; do
  [ -z "$rel" ] && continue
  if [ ! -e "$MERGE_DEST/$rel" ]; then
    UN_FILES_KEPT=0
  fi
  if ! grep -Fq "$MERGE_DEST/$rel" "$T/un.out"; then
    UN_FILES_LISTED=0
  fi
done < "$REPO/MANIFEST"
check "9. uninstall: no borra archivos de MANIFEST" "1" "$UN_FILES_KEPT"
check "9. uninstall: lista archivos de MANIFEST en stdout" "1" "$UN_FILES_LISTED"

# 10. Instalación limpia + PHOENIX_DRY_RUN=1 smart-rescue.sh SCOUT
echo hola > "$T/prompt.md"
DRY_ROUTER_RC=0
HOME="$CLEAN_HOME" PHOENIX_DRY_RUN=1 "$CLEAN_DEST/scripts/smart-rescue.sh" SCOUT "$T/prompt.md" "$T" >"$T/scout.out" 2>"$T/scout.err" || DRY_ROUTER_RC=$?
check "10. smart-rescue SCOUT dry-run: exit 0" "0" "$DRY_ROUTER_RC"
grep -Fq "TIER=SCOUT" "$T/scout.out" && SCOUT_OK=1 || SCOUT_OK=0
check "10. smart-rescue SCOUT dry-run: imprime TIER=SCOUT" "1" "$SCOUT_OK"

# 11. Sin codex/agy en PATH el router salta al siguiente candidato (claude simulado)
CLAUDE_BIN="$T/bin-only-claude"
link_bin "$CLAUDE_BIN" bash sh git jq awk sed grep cat tr wc mktemp rm cp mv mkdir date find tail head cut paste sort chmod dirname basename env touch ls
cat > "$CLAUDE_BIN/claude" <<'EOF'
#!/bin/sh
echo CLAUDE_OK
EOF
chmod +x "$CLAUDE_BIN/claude"

ROUTER_RC=0
HOME="$CLEAN_HOME" PATH="$CLAUDE_BIN" PHOENIX_DEPTH=0 PHOENIX_PRESSURE_CLAUDE=0 PHOENIX_PRESSURE_CODEX=0 PHOENIX_PRESSURE_GEMINI=0 \
  "$CLEAN_DEST/scripts/smart-rescue.sh" BUILDER "$T/prompt.md" "$T" >"$T/builder.out" 2>"$T/builder.err" || ROUTER_RC=$?
check "11. router sin codex/agy: exit 0" "0" "$ROUTER_RC"
BUILDER_OUT=$(cat "$T/builder.out")
check "11. router sin codex/agy: stdout CLAUDE_OK" "CLAUDE_OK" "$BUILDER_OUT"
grep -Fq "[PHOENIX] author=claude" "$T/builder.err" && BUILDER_AUTHOR=1 || BUILDER_AUTHOR=0
check "11. router sin codex/agy: stderr reporta author=claude" "1" "$BUILDER_AUTHOR"

# 12. Sin referencias personales
PERS_HITS=$(grep -rni 'alejandro' "$REPO/scripts" "$REPO/skills" "$REPO/docs/CLAUDE-global-block.md" "$REPO/README.md" | wc -l | tr -d ' ')
check "12. sin referencias personales (alejandro)" "0" "$PERS_HITS"

echo "fallos: $FAILS"
[ "$FAILS" -eq 0 ]
