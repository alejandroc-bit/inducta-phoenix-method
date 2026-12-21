#!/usr/bin/env bash
# PreToolUse de Claude Code: en proyectos Phoenix, `gh pr merge` va por phoenix-merge.sh.
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
block() {
  local merge
  merge=$(printf '%s' "$HERE/phoenix-merge.sh" | sed "s/'/'\\\\''/g")
  printf "phoenix: no uses 'gh pr merge' aquí; une con '%s' <pr>\n" "$merge" >&2
  exit 2
}
input=$(cat)

# Si no se puede leer el JSON y huele a unión, se frena (sin bloquear todo lo demás)
unreadable() { case "$input" in *"gh pr merge"*) block ;; esac; exit 0; }
tool=$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null) || unreadable
[ "$tool" = Bash ] || exit 0
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null) || unreadable
dir=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null) || unreadable

# Un tramo por línea (; && || |), sin interpretar el shell
printf '%s\n' "$cmd" | awk '{gsub(/;|&&|\|/, "\n")} 1' |
  grep -E '^[[:space:]]*gh[[:space:]]+pr[[:space:]]+merge([[:space:]]|$)' |
  grep -qvE '^[[:space:]]*gh[[:space:]]+pr[[:space:]]+merge[[:space:]]+([0-9]+[[:space:]]+)?--help[[:space:]]*$' || exit 0

while [ -n "$dir" ]; do
  grep -qs "Inducta Phoenix" "$dir/CLAUDE.md" && block
  parent=$(dirname "$dir")
  [ "$parent" = "$dir" ] && break
  dir=$parent
done
exit 0
