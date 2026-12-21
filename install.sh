#!/usr/bin/env bash
# Instala Inducta Phoenix en ~/.claude (o $CLAUDE_HOME) con respaldo seguro.
# Uso: ./install.sh [--dry-run] [--force-models]
set -eu

DRY_RUN=0
FORCE_MODELS=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      ;;
    --force-models)
      FORCE_MODELS=1
      ;;
    *)
      echo "Uso: $0 [--dry-run] [--force-models]" >&2
      exit 1
      ;;
  esac
  shift
done

REPO=$(cd "$(dirname "$0")" && pwd -P)
DEST="${CLAUDE_HOME:-$HOME/.claude}"

# Normaliza DEST a ruta absoluta sin crear el directorio
case "$DEST" in
  /*) ;;
  *) DEST="$(pwd -P)/$DEST" ;;
esac
while [ "$DEST" != "/" ] && [ "${DEST%/}" != "$DEST" ]; do
  DEST="${DEST%/}"
done

# Verificación de dependencias requeridas (antes de escribir nada)
missing_req=""
for cmd in git jq rsync; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    if [ -z "$missing_req" ]; then
      missing_req="$cmd"
    else
      missing_req="$missing_req $cmd"
    fi
  fi
done
if [ -n "$missing_req" ]; then
  echo "[ERROR] Faltan dependencias requeridas: $missing_req" >&2
  exit 1
fi

# Verificación de CLIs opcionales
missing_opt=""
for cmd in claude codex agy; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    if [ -z "$missing_opt" ]; then
      missing_opt="$cmd"
    else
      missing_opt="$missing_opt $cmd"
    fi
  fi
done
if [ -n "$missing_opt" ]; then
  echo "[AVISO] CLIs no encontrados en PATH: $missing_opt (el router usará los proveedores disponibles)."
fi

TODAY=$(date +%F)
SETTINGS="$DEST/settings.json"
CLAUDE_MD="$DEST/CLAUDE.md"
BLOCK_SRC="$REPO/docs/CLAUDE-global-block.md"
BEGIN_MARK="<!-- INDUCTA-PHOENIX:BEGIN -->"
END_MARK="<!-- INDUCTA-PHOENIX:END -->"
HEADING="# Orquestación Multi-Modelo: Inducta Phoenix"

backup_file() {
  local src="$1"
  local base="${src}.bak-${TODAY}"
  local dst="$base"
  local n=1
  while [ -e "$dst" ] || [ -L "$dst" ]; do
    dst="${base}.${n}"
    n=$((n + 1))
  done
  cp -p "$src" "$dst"
}

shell_cmd_path() {
  local p="$1"
  if [ -z "$p" ]; then
    printf "''"
    return 0
  fi
  local needs_quote=0
  (
    LC_ALL=C
    case "$p" in
      *[!A-Za-z0-9._/@:+-]*) exit 0 ;;
      *) exit 1 ;;
    esac
  ) && needs_quote=1 || needs_quote=0

  if [ "$needs_quote" -eq 1 ]; then
    local escaped
    escaped=$(printf '%s' "$p" | sed "s/'/'\\\\''/g")
    printf "'%s'" "$escaped"
  else
    printf '%s' "$p"
  fi
}

validate_settings_json() {
  local file="$1"
  if [ ! -f "$file" ]; then
    echo "[ERROR] $file no es un archivo regular legible." >&2
    exit 1
  fi
  if ! jq -se '
    (length == 1)
    and (.[0] | (type == "object")
      and (if (has("hooks") and .hooks != null) then
             (.hooks | type == "object")
             and (if ((.hooks | has("UserPromptSubmit")) and .hooks.UserPromptSubmit != null)
                  then (.hooks.UserPromptSubmit | type == "array")
                  else true end)
             and (if ((.hooks | has("PreToolUse")) and .hooks.PreToolUse != null)
                  then (.hooks.PreToolUse | type == "array")
                  else true end)
           else true end))
  ' "$file" >/dev/null 2>&1; then
    echo "[ERROR] $file no es un objeto JSON válido o tiene tipos inválidos en .hooks / .hooks.UserPromptSubmit / .hooks.PreToolUse." >&2
    exit 1
  fi
}

atomic_write() {
  local src="$1"
  local dst="$2"
  local base
  base=$(basename "$dst")
  TMP_DST=$(mktemp "$DEST/.${base}.XXXXXX")
  if [ -e "$dst" ]; then
    cp -p "$dst" "$TMP_DST"
    cat "$src" > "$TMP_DST"
  else
    cat "$src" > "$TMP_DST"
    chmod 0644 "$TMP_DST"
  fi
  mv -f "$TMP_DST" "$dst"
  TMP_DST=""
}

TMP_WORK=""
TMP_DST=""
cleanup() {
  if [ -n "$TMP_WORK" ]; then
    rm -rf "$TMP_WORK"
  fi
  if [ -n "$TMP_DST" ]; then
    rm -f "$TMP_DST"
  fi
}
trap cleanup EXIT

# Validación temprana de archivos fuente y settings.json antes de escribir nada
if [ ! -f "$REPO/MANIFEST" ]; then
  echo "[ERROR] No se encontró $REPO/MANIFEST" >&2
  exit 1
fi
if [ ! -f "$BLOCK_SRC" ]; then
  echo "[ERROR] No se encontró $BLOCK_SRC" >&2
  exit 1
fi
if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ]; then
  validate_settings_json "$SETTINGS"
fi

TMP_WORK=$(mktemp -d "${TMPDIR:-/tmp}/phoenix-install.XXXXXX")
CHANGED=0
PRINTED=0

# --- 1. Copia de MANIFEST y protección de phoenix-models.json ---
if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$DEST"
fi

RSYNC_OPTS=(-a -i --backup "--suffix=.bak-${TODAY}")
if [ "$DRY_RUN" -eq 1 ]; then
  RSYNC_OPTS+=(-n)
fi

if [ ! -e "$DEST/phoenix-models.json" ]; then
  rsync_out=$(rsync "${RSYNC_OPTS[@]}" --files-from="$REPO/MANIFEST" "$REPO/" "$DEST/")
  if [ -n "$rsync_out" ]; then
    printf '%s\n' "$rsync_out"
    CHANGED=1
    PRINTED=1
  fi
else
  rsync_out=$(
    {
      grep_rc=0
      grep -vx 'phoenix-models.json' "$REPO/MANIFEST" || grep_rc=$?
      if [ "$grep_rc" -gt 1 ]; then
        exit "$grep_rc"
      fi
    } | rsync "${RSYNC_OPTS[@]}" --files-from=- "$REPO/" "$DEST/"
  )
  if [ -n "$rsync_out" ]; then
    printf '%s\n' "$rsync_out"
    CHANGED=1
    PRINTED=1
  fi

  if ! cmp -s "$REPO/phoenix-models.json" "$DEST/phoenix-models.json"; then
    if [ "$FORCE_MODELS" -eq 0 ]; then
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "[AVISO] phoenix-models.json difiere; se conservaría y se dejaría la versión nueva en $DEST/phoenix-models.json.nuevo (usar --force-models para sobrescribir)."
        CHANGED=1
        PRINTED=1
      else
        if [ ! -e "$DEST/phoenix-models.json.nuevo" ] || ! cmp -s "$REPO/phoenix-models.json" "$DEST/phoenix-models.json.nuevo"; then
          cp -p "$REPO/phoenix-models.json" "$DEST/phoenix-models.json.nuevo"
          CHANGED=1
        fi
        echo "[AVISO] phoenix-models.json existente se conservó; la nueva versión quedó en $DEST/phoenix-models.json.nuevo (usar --force-models para sobrescribir)."
        PRINTED=1
      fi
    else
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "se respaldaría y sobrescribiría $DEST/phoenix-models.json"
        CHANGED=1
        PRINTED=1
      else
        backup_file "$DEST/phoenix-models.json"
        cp -p "$REPO/phoenix-models.json" "$DEST/phoenix-models.json"
        echo "actualizado $DEST/phoenix-models.json"
        CHANGED=1
        PRINTED=1
      fi
    fi
  fi
fi

# --- 2. Hooks en $DEST/settings.json ---
REMINDER_CMD=$(shell_cmd_path "$DEST/scripts/phoenix-reminder.sh")
GUARD_CMD=$(shell_cmd_path "$DEST/scripts/phoenix-gh-guard.sh")

JQ_INSTALL_FILTER='
def is_cmd_str:
  (type == "object") and ((.command | type) == "string");
def is_reminder_hook:
  is_cmd_str and ((.command | contains("phoenix-reminder.sh")) or (.command | contains("INDUCTA-PHOENIX")));
def is_legacy_reminder_hook:
  is_cmd_str and (.command | contains("INDUCTA-PHOENIX")) and ((.command | contains("phoenix-reminder.sh")) | not);
def is_guard_hook:
  is_cmd_str and (.command | contains("phoenix-gh-guard.sh"));
def group_has(f):
  (type == "object") and ((.hooks // null) | if type == "array" then any(.[]; f) else false end);

.hooks = (if (.hooks == null) then {} else .hooks end)
| .hooks.UserPromptSubmit = (
    (.hooks.UserPromptSubmit // [])
    | if any(.[]; group_has(is_reminder_hook)) then
        map(
          if (type == "object") and ((.hooks // null) | type == "array") then
            .hooks |= map(if is_legacy_reminder_hook then .command = $rem else . end)
          else
            .
          end
        )
      else
        . + [{"hooks": [{"type": "command", "command": $rem}]}]
      end
  )
| .hooks.PreToolUse = (
    (.hooks.PreToolUse // [])
    | if any(.[]; group_has(is_guard_hook)) then
        .
      else
        . + [{"matcher": "Bash", "hooks": [{"type": "command", "command": $guard}]}]
      end
  )
'

if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ]; then
  jq --arg rem "$REMINDER_CMD" --arg guard "$GUARD_CMD" "$JQ_INSTALL_FILTER" "$SETTINGS" > "$TMP_WORK/settings.json"
  if ! jq -n --slurpfile a "$SETTINGS" --slurpfile b "$TMP_WORK/settings.json" -e '$a[0] == $b[0]' >/dev/null; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "se actualizaría $SETTINGS (hooks Inducta Phoenix)"
    else
      backup_file "$SETTINGS"
      atomic_write "$TMP_WORK/settings.json" "$SETTINGS"
      echo "actualizado $SETTINGS (hooks Inducta Phoenix)"
    fi
    CHANGED=1
    PRINTED=1
  fi
else
  printf '{}' | jq --arg rem "$REMINDER_CMD" --arg guard "$GUARD_CMD" "$JQ_INSTALL_FILTER" > "$TMP_WORK/settings.json"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "se crearía $SETTINGS (hooks Inducta Phoenix)"
  else
    atomic_write "$TMP_WORK/settings.json" "$SETTINGS"
    echo "creado $SETTINGS (hooks Inducta Phoenix)"
  fi
  CHANGED=1
  PRINTED=1
fi

# --- 3. Bloque global en $DEST/CLAUDE.md ---
if [ ! -e "$CLAUDE_MD" ] && [ ! -L "$CLAUDE_MD" ]; then
  {
    printf '%s\n' "$BEGIN_MARK"
    awk '1' "$BLOCK_SRC"
    printf '%s\n' "$END_MARK"
  } > "$TMP_WORK/CLAUDE.md"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "se crearía $CLAUDE_MD (bloque INDUCTA-PHOENIX)"
  else
    atomic_write "$TMP_WORK/CLAUDE.md" "$CLAUDE_MD"
    echo "creado $CLAUDE_MD (bloque INDUCTA-PHOENIX)"
  fi
  CHANGED=1
  PRINTED=1
else
  counts=$(awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
    $0 == begin { bc++; if (bl == 0) bl = NR }
    $0 == end   { ec++; if (el == 0) el = NR }
    END { printf "%d %d %d %d\n", bc+0, ec+0, bl+0, el+0 }
  ' "$CLAUDE_MD")
  read -r b_cnt e_cnt b_line e_line <<EOF
$counts
EOF

  if [ "$b_cnt" -eq 1 ] && [ "$e_cnt" -eq 1 ] && [ "$b_line" -lt "$e_line" ]; then
    BLOCK_SRC="$BLOCK_SRC" awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
      BEGIN { src = ENVIRON["BLOCK_SRC"]; skipping = 0 }
      $0 == begin {
        print begin
        while ((getline line < src) > 0) print line
        close(src)
        print end
        skipping = 1
        next
      }
      $0 == end && skipping {
        skipping = 0
        next
      }
      !skipping { print }
    ' "$CLAUDE_MD" > "$TMP_WORK/CLAUDE.md"
    if ! cmp -s "$CLAUDE_MD" "$TMP_WORK/CLAUDE.md"; then
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "se actualizaría $CLAUDE_MD (bloque INDUCTA-PHOENIX)"
      else
        backup_file "$CLAUDE_MD"
        atomic_write "$TMP_WORK/CLAUDE.md" "$CLAUDE_MD"
        echo "actualizado $CLAUDE_MD (bloque INDUCTA-PHOENIX)"
      fi
      CHANGED=1
      PRINTED=1
    fi
  elif [ "$b_cnt" -ne 0 ] || [ "$e_cnt" -ne 0 ]; then
    echo "[AVISO] $CLAUDE_MD tiene marcadores INDUCTA-PHOENIX incompletos o inválidos; no se toca."
    PRINTED=1
  else
    if grep -Fq "$HEADING" "$CLAUDE_MD"; then
      echo "[AVISO] $CLAUDE_MD ya contiene '$HEADING' sin marcadores; no se duplica."
      PRINTED=1
    else
      {
        if [ -s "$CLAUDE_MD" ]; then
          cat "$CLAUDE_MD"
          if [ -n "$(tail -c 1 "$CLAUDE_MD")" ]; then
            printf '\n'
          fi
          printf '\n'
        fi
        printf '%s\n' "$BEGIN_MARK"
        awk '1' "$BLOCK_SRC"
        printf '%s\n' "$END_MARK"
      } > "$TMP_WORK/CLAUDE.md"
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "se añadiría bloque INDUCTA-PHOENIX en $CLAUDE_MD"
      else
        backup_file "$CLAUDE_MD"
        atomic_write "$TMP_WORK/CLAUDE.md" "$CLAUDE_MD"
        echo "actualizado $CLAUDE_MD (bloque INDUCTA-PHOENIX añadido)"
      fi
      CHANGED=1
      PRINTED=1
    fi
  fi
fi

if [ "$CHANGED" -eq 0 ] && [ "$PRINTED" -eq 0 ]; then
  echo "sin cambios"
fi
if [ "$DRY_RUN" -eq 1 ]; then
  echo "(dry-run: nada se escribió)"
fi
exit 0
