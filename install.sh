#!/usr/bin/env bash
# Instala el repo en ~/.claude (rsync sin --delete). Respalda cada archivo que cambia (.bak-AAAA-MM-DD).
# Uso: ./install.sh [--dry-run]
set -eu
REPO=$(cd "$(dirname "$0")" && pwd -P)
DEST="${CLAUDE_HOME:-$HOME/.claude}"
N=""; [ "${1:-}" = "--dry-run" ] && N="-n"
mkdir -p "$DEST"
out=$(rsync -a $N -i --backup --suffix=".bak-$(date +%F)" --files-from="$REPO/MANIFEST" "$REPO/" "$DEST/")
if [ -z "$out" ]; then echo "sin cambios"; else echo "$out"; fi
[ -n "$N" ] && echo "(dry-run: nada se escribió)"
exit 0
