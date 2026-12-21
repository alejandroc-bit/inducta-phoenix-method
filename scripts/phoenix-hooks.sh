#!/usr/bin/env bash
# phoenix-hooks.sh install|uninstall|status <repo>
set -u
die() { echo "phoenix-hooks: $*" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P) || die "sin ruta propia"
PRE_PUSH="$HERE/phoenix-pre-push.sh"
sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }
body() { printf '#!/bin/sh\n# phoenix-pre-push-hook\nexec %s "$@"\n' "$(sq "$PRE_PUSH")"; }
legacy_body() { printf '#!/bin/sh\n# phoenix-pre-push-hook\nexec "$HOME/.claude/scripts/phoenix-pre-push.sh" "$@"\n'; }

[ $# -eq 2 ] || die "uso: phoenix-hooks.sh install|uninstall|status <repo>"
# Manda <repo>, no variables heredadas
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR
cd "$2" || die "no existe $2"
common=$(git rev-parse --git-common-dir) && common=$(cd "$common" && pwd -P) || die "$2 no es un repositorio git"
hook="$common/hooks/pre-push"

# Sólo los dos formatos exactos de Phoenix, nunca enlaces.
ours() {
  [ -f "$hook" ] && [ ! -L "$hook" ] || return 1
  body | cmp -s - "$hook" || legacy_body | cmp -s - "$hook"
}
exists() { [ -e "$hook" ] || [ -L "$hook" ]; }
hooks_path=$(git config --get core.hooksPath); hp=$?
[ "$hp" -le 1 ] || die "no se pudo leer la configuración de git"

case "$1" in
  install)
    [ "$hp" -eq 1 ] || die "core.hooksPath está puesto ('$hooks_path'): git ignoraría el hook; no se instala"
    exists && ! ours && die "ya hay un pre-push ajeno en $hook; no se pisa"
    # Atómico: temporal en la misma carpeta y mv
    mkdir -p "$common/hooks" && tmp=$(mktemp "$hook.XXXXXX") || die "no se pudo crear el temporal"
    body > "$tmp" && chmod 755 "$tmp" && mv -f "$tmp" "$hook" || { rm -f "$tmp"; die "no se pudo escribir $hook"; }
    echo "instalado: $hook" ;;
  uninstall)
    if ours; then rm "$hook" || die "no se pudo borrar $hook"; echo "desinstalado: $hook"
    elif exists; then echo "pre-push ajeno, no se toca: $hook"
    else echo "no estaba instalado"; fi ;;
  status)
    if [ "$hp" -eq 0 ]; then echo "inactivo: core.hooksPath='$hooks_path'"
    elif ours && [ -x "$hook" ]; then echo "instalado"
    elif exists; then echo "pre-push ajeno o no ejecutable"
    else echo "no instalado"; fi ;;
  *) die "acción desconocida: $1" ;;
esac
