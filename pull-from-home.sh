#!/usr/bin/env bash
# Trae al repo los archivos de MANIFEST desde ~/.claude (captura cambios hechos allá directamente).
set -eu
REPO=$(cd "$(dirname "$0")" && pwd -P)
SRC="${CLAUDE_HOME:-$HOME/.claude}"
rsync -a --files-from="$REPO/MANIFEST" "$SRC/" "$REPO/"
git -C "$REPO" status --short
