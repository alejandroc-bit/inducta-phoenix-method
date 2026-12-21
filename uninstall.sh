#!/usr/bin/env bash
# Desinstala los hooks de Inducta Phoenix en settings.json y el bloque de CLAUDE.md.
# No borra los archivos copiados; los lista para eliminación manual.
set -eu

REPO=$(cd "$(dirname "$0")" && pwd -P)
DEST="${CLAUDE_HOME:-$HOME/.claude}"

# Normaliza DEST a ruta absoluta
case "$DEST" in
  /*) ;;
  *) DEST="$(pwd -P)/$DEST" ;;
esac
while [ "$DEST" != "/" ] && [ "${DEST%/}" != "$DEST" ]; do
  DEST="${DEST%/}"
done

TODAY=$(date +%F)
SETTINGS="$DEST/settings.json"
CLAUDE_MD="$DEST/CLAUDE.md"
BEGIN_MARK="<!-- INDUCTA-PHOENIX:BEGIN -->"
END_MARK="<!-- INDUCTA-PHOENIX:END -->"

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

ends_with_nl() {
  local f="$1"
  [ -s "$f" ] || return 1
  local last nlx
  last=$(tail -c 1 "$f"; printf 'x')
  nlx=$(printf '\nx')
  [ "$last" = "$nlx" ]
}

analyze_claude_md() {
  awk -v begin="$BEGIN_MARK" -v end="$END_MARK" '
    function count_literal(s, pat,    cnt, pos, plen) {
      plen = length(pat)
      if (plen == 0) return 0
      cnt = 0
      while ((pos = index(s, pat)) > 0) {
        cnt++
        s = substr(s, pos + plen)
      }
      return cnt
    }
    {
      nbc = count_literal($0, begin)
      if (nbc > 0) {
        bc += nbc
        if (bl == 0) {
          bl = NR
          b_eol = (length($0) >= length(begin) && substr($0, length($0) - length(begin) + 1) == begin) ? 1 : 0
        }
      }
      nec = count_literal($0, end)
      if (nec > 0) {
        ec += nec
        if (el == 0) {
          el = NR
          e_exact = ($0 == end) ? 1 : 0
        }
      }
    }
    END {
      printf "%d %d %d %d %d %d\n", bc+0, ec+0, bl+0, el+0, b_eol+0, e_exact+0
    }
  ' "$1"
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

# Si existe settings.json, exigir jq y validarlo antes de tocar cualquier archivo
if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ]; then
  if ! command -v jq >/dev/null 2>&1; then
    echo "[ERROR] Falta jq (necesario para editar $SETTINGS)." >&2
    exit 1
  fi
  validate_settings_json "$SETTINGS"
fi

TMP_WORK=$(mktemp -d "${TMPDIR:-/tmp}/phoenix-uninstall.XXXXXX")

# --- 1. Hooks en $DEST/settings.json ---
if [ -e "$SETTINGS" ] || [ -L "$SETTINGS" ]; then
  JQ_UNINSTALL_FILTER='
def is_cmd_str:
  (type == "object") and ((.command | type) == "string");
def is_reminder_hook:
  is_cmd_str and ((.command | contains("phoenix-reminder.sh")) or (.command | contains("INDUCTA-PHOENIX")));
def is_guard_hook:
  is_cmd_str and (.command | contains("phoenix-gh-guard.sh"));
def prune_group(pred):
  if (type == "object") and ((.hooks // null) | type == "array") then
    (.hooks | map(select(pred | not))) as $kept
    | if (($kept | length) < (.hooks | length)) and (($kept | length) == 0) then
        empty
      else
        .hooks = $kept
      end
  else
    .
  end;

if ((.hooks // null) | type) == "object" then
  .hooks |= (
    (if ((.UserPromptSubmit // null) | type) == "array" then
       .UserPromptSubmit |= map(prune_group(is_reminder_hook))
     else . end)
    | (if ((.PreToolUse // null) | type) == "array" then
         .PreToolUse |= map(prune_group(is_guard_hook))
       else . end)
  )
else
  .
end
'
  jq "$JQ_UNINSTALL_FILTER" "$SETTINGS" > "$TMP_WORK/settings.json"
  if ! jq -n --slurpfile a "$SETTINGS" --slurpfile b "$TMP_WORK/settings.json" -e '$a[0] == $b[0]' >/dev/null; then
    backup_file "$SETTINGS"
    atomic_write "$TMP_WORK/settings.json" "$SETTINGS"
    echo "hooks de Inducta Phoenix eliminados de $SETTINGS"
  else
    echo "sin hooks de Inducta Phoenix en $SETTINGS"
  fi
fi

# --- 2. Bloque en $DEST/CLAUDE.md ---
if [ -f "$CLAUDE_MD" ]; then
  counts=$(analyze_claude_md "$CLAUDE_MD")
  set -- $counts
  b_cnt=$1
  e_cnt=$2
  b_line=$3
  e_line=$4
  b_eol=$5
  e_exact=$6

  if [ "$b_cnt" -eq 1 ] && [ "$e_cnt" -eq 1 ] && [ "$b_line" -lt "$e_line" ] && [ "$b_eol" -eq 1 ] && [ "$e_exact" -eq 1 ]; then
    has_nl=0
    if ends_with_nl "$CLAUDE_MD"; then
      has_nl=1
    fi
    awk -v begin="$BEGIN_MARK" -v b_line="$b_line" -v e_line="$e_line" -v has_nl="$has_nl" '
      { lines[NR] = $0 }
      END {
        total = NR
        for (i = 1; i < b_line; i++) {
          printf "%s\n", lines[i]
        }
        pos = index(lines[b_line], begin)
        if (pos > 1) {
          printf "%s", substr(lines[b_line], 1, pos - 1)
        }
        for (i = e_line + 1; i <= total; i++) {
          printf "%s", lines[i]
          if (i < total || has_nl) {
            printf "\n"
          }
        }
      }
    ' "$CLAUDE_MD" > "$TMP_WORK/CLAUDE.md"
    backup_file "$CLAUDE_MD"
    atomic_write "$TMP_WORK/CLAUDE.md" "$CLAUDE_MD"
    echo "bloque INDUCTA-PHOENIX eliminado de $CLAUDE_MD"
  elif [ "$b_cnt" -ne 0 ] || [ "$e_cnt" -ne 0 ]; then
    echo "[AVISO] $CLAUDE_MD tiene marcadores INDUCTA-PHOENIX incompletos o inválidos; no se toca."
  else
    echo "sin marcadores INDUCTA-PHOENIX en $CLAUDE_MD"
  fi
fi

# --- 3. Listar archivos copiados (no se borra ninguno) ---
found_any=0
if [ -f "$REPO/MANIFEST" ]; then
  while IFS= read -r rel || [ -n "$rel" ]; do
    [ -z "$rel" ] && continue
    if [ -e "$DEST/$rel" ] || [ -L "$DEST/$rel" ]; then
      if [ "$found_any" -eq 0 ]; then
        echo "Archivos conservados (no eliminados; pueden borrarse manualmente):"
        found_any=1
      fi
      echo "  $DEST/$rel"
    fi
  done < "$REPO/MANIFEST"
fi
if [ -e "$DEST/phoenix-models.json.nuevo" ] || [ -L "$DEST/phoenix-models.json.nuevo" ]; then
  if [ "$found_any" -eq 0 ]; then
    echo "Archivos conservados (no eliminados; pueden borrarse manualmente):"
    found_any=1
  fi
  echo "  $DEST/phoenix-models.json.nuevo"
fi
if [ "$found_any" -eq 0 ]; then
  echo "No se encontraron archivos de MANIFEST en $DEST."
fi

exit 0
