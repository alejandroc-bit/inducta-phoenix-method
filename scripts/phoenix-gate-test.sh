#!/usr/bin/env bash
# Pruebas de la compuerta: pre-push, instalador, unión de PR y guardia de gh. gh es simulado.
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
T=$(mktemp -d) && [ -d "$T" ] || exit 1
T=$(cd "$T" && pwd -P); trap 'rm -rf "$T"' EXIT
FAILS=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (quería $2, salió $3)"; FAILS=$((FAILS+1)); fi; }
unset GIT_DIR GIT_WORK_TREE

# HOME propio: el hook instalado llama a $HOME/.claude/scripts/phoenix-pre-push.sh
export HOME="$T/home"; mkdir -p "$HOME/.claude/scripts" "$T/bin"
export XDG_CONFIG_HOME="$HOME/.config"
# Simula configuración heredada con archivos de prueba.
export GIT_CONFIG_GLOBAL="$T/ajeno" GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_COUNT=0
unset GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_COUNT
cp "$HERE/phoenix-pre-push.sh" "$HOME/.claude/scripts/" 2>/dev/null
cat > "$T/bin/gh" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$GH_LOG"
case "$*" in
  "pr view"*)   printf '{"headRefOid":"%s","baseRefName":"main"}\n' "$GH_HEAD" ;;
  "pr checks"*) exit "${GH_CHECKS:-0}" ;;
esac
EOF
chmod +x "$T/bin/gh"; export PATH="$T/bin:$PATH" GH_LOG="$T/gh.log"
git config --global user.name t; git config --global user.email t@t.test; git config --global init.defaultBranch main
check "git sólo configura el HOME de prueba" 0 "$([ -f "$HOME/.gitconfig" ] && [ ! -e "$T/ajeno" ]; echo $?)"
check "descarta la configuración heredada" "" "${GIT_CONFIG_SYSTEM-}${GIT_CONFIG_COUNT-}"

git init -q --bare "$T/remote.git"; git -C "$T/remote.git" config receive.denyDeleteCurrent ignore
R="$T/repo"; git clone -q "$T/remote.git" "$R" 2>/dev/null
g() { git -C "$R" "$@"; }
commit() { echo "$1" >> "$R/f"; g add -A; g commit -qm "$1"; g rev-parse HEAD; }
pass() { mkdir -p "$R/.git/phoenix"; echo "base=$2" > "$R/.git/phoenix/pass-$1"; }
rc() { "$@" >/dev/null 2>&1; echo $?; }
refused() { if "$@" >/dev/null 2>&1; then echo permitido; else echo rechazado; fi; }
allowed() { if "$@" >/dev/null 2>&1; then echo permitido; else echo rechazado; fi; }
prepush() { (cd "$R" && "$HERE/phoenix-pre-push.sh" <<< "$1"); }

check "instala" 0 "$(rc "$HERE/phoenix-hooks.sh" install "$R")"
check "reinstalar no falla" 0 "$(rc "$HERE/phoenix-hooks.sh" install "$R")"
BASE=$(commit base)
check "primer push de main permitido" permitido "$(allowed g push -q origin main)"
g checkout -qb rama; C1=$(commit uno)
check "push de una rama normal" permitido "$(allowed g push -q origin rama)"
check "a main sin PASS" rechazado "$(refused g push -q origin rama:main)"
check "reflog con espacios exige PASS" rechazado "$(refused prepush "HEAD@{1 minute ago} $C1 refs/heads/main $BASE")"
PID=$(g diff "$BASE" "$C1" | git patch-id --stable | cut -d' ' -f1); mkdir -p "$R/.git/phoenix"; echo "base=$BASE" > "$R/.git/phoenix/patch-$PID"
check "mismo parche ya juzgado vale en otro commit" permitido "$(allowed prepush "x $C1 refs/heads/main $BASE")"
rm "$R/.git/phoenix/patch-$PID"
g config remote.origin.push refs/heads/rama:refs/heads/main
check "a main por configuración, sin PASS" rechazado "$(refused g push -q origin)"
g config --unset remote.origin.push
C2=$(commit dos)
pass "$C2" "$C1"
check "PASS con base recortada" rechazado "$(refused g push -q origin rama:main)"
pass "$C2" "$BASE"
check "reflog con espacios y PASS" permitido "$(allowed prepush "HEAD@{1 minute ago} $C2 refs/heads/main $BASE")"
C3=$(commit tres)
check "commit posterior al PASS" rechazado "$(refused g push -q origin rama:main)"
check "con PASS que cubre todo" permitido "$(allowed g push -q origin "$C2:main")"
check "borrar main" rechazado "$(refused g push -q origin :main)"
g tag -a v1 -m v1; check "etiquetas pasan" permitido "$(allowed g push -q origin v1)"
g worktree add -q "$T/wt" -b otra >/dev/null; echo x >> "$T/wt/f"; git -C "$T/wt" commit -qam wt
check "desde un worktree también frena" rechazado "$(refused git -C "$T/wt" push -q origin otra:main)"
mv "$HOME/.claude/scripts/phoenix-pre-push.sh" "$T/aside"
check "sin el script, no pasa nada" rechazado "$(refused g push -q origin rama)"
mv "$T/aside" "$HOME/.claude/scripts/phoenix-pre-push.sh"
check "desinstala" 0 "$(rc "$HERE/phoenix-hooks.sh" uninstall "$R")"
check "  ...y ya no frena" 0 "$([ -e "$R/.git/hooks/pre-push" ] && echo 1 || echo 0)"
printf '#!/bin/sh\nexit 0\n' > "$R/.git/hooks/pre-push"
check "no pisa un hook ajeno" rechazado "$(refused "$HERE/phoenix-hooks.sh" install "$R")"
check "ni lo borra" 0 "$("$HERE/phoenix-hooks.sh" uninstall "$R" >/dev/null 2>&1; [ -e "$R/.git/hooks/pre-push" ] && echo 0 || echo 1)"
rm "$R/.git/hooks/pre-push"; "$HERE/phoenix-hooks.sh" install "$R" >/dev/null 2>&1; echo 'otra-validacion' >> "$R/.git/hooks/pre-push"
"$HERE/phoenix-hooks.sh" uninstall "$R" >/dev/null 2>&1
check "un hook nuestro editado a mano no se borra" 1 "$(grep -c otra-validacion "$R/.git/hooks/pre-push" 2>/dev/null || echo 0)"
check "ni se pisa" rechazado "$(refused "$HERE/phoenix-hooks.sh" install "$R")"
rm "$R/.git/hooks/pre-push"; g config core.hooksPath .husky
check "con core.hooksPath se niega" rechazado "$(refused "$HERE/phoenix-hooks.sh" install "$R")"
g config --unset core.hooksPath

# --- unión de PR
merge() { (cd "$R" && "$HERE/phoenix-merge.sh" "$@") >/dev/null 2>&1; echo $?; }
ok() { [ "$1" = 0 ] && echo 0 || echo 1; }
export GH_HEAD="$C3"; : > "$GH_LOG"
check "PR sin PASS no se une" 1 "$(ok "$(merge 7 --squash)")"
check "  ...ni se llama a gh pr merge" 0 "$(grep -c '^pr merge' "$GH_LOG")"
pass "$C3" "$BASE"
g replace "$C2" "$BASE"
check "pre-push usa la ascendencia original" permitido "$(allowed prepush "refs/heads/rama $C3 refs/heads/main $C2")"
g replace -d "$C2" >/dev/null
check "PR con PASS se une" 0 "$(merge 7 --squash)"
check "  ...atado al commit revisado" 1 "$(grep -c -- "pr merge 7 --squash --match-head-commit $C3" "$GH_LOG")"
: > "$GH_LOG"
for flag in --auto --admin "--match-head-commit=$C1"; do
  check "rechaza $flag" 1 "$(ok "$(merge 7 "$flag")")"
done
check "CI en rojo (sin workflows en el commit) se une" 0 "$(GH_CHECKS=1 merge 7)"
mkdir -p "$R/.github/workflows"; echo "on: push" > "$R/.github/workflows/ci.yml"; C4=$(commit ci); export GH_HEAD="$C4"; pass "$C4" "$BASE"; : > "$GH_LOG"
check "CI en rojo con workflows no se une" 1 "$(ok "$(GH_CHECKS=1 merge 7)")"
check "  ...ni se llama a gh pr merge" 0 "$(grep -c '^pr merge' "$GH_LOG")"
: > "$GH_LOG"
check "CI en verde se une" 0 "$(merge 7)"
check "view, checks y merge usan origin" "view checks merge" \
  "$(awk -v opt=" -R $T/remote.git " '{print index($0 " ", opt) ? $2 : "sin origin"}' "$GH_LOG" | paste -sd ' ' -)"
pass "$C4" "$C3"
check "PASS con base recortada no une" 1 "$(ok "$(merge 7)")"

g rm -rq .github; mkdir -p "$R/.github"; echo x > "$R/.github/workflows"; C5=$(commit archivo); export GH_HEAD="$C5"; pass "$C5" "$BASE"
check "un archivo llamado workflows no exige CI" 0 "$(GH_CHECKS=1 merge 7)"
g replace "$C5" "$C4"
check "CI usa el árbol original del PR" 0 "$(GH_CHECKS=1 merge 7)"
g replace -d "$C5" >/dev/null

# --- guardia de gh
echo '# Inducta Phoenix' > "$T/CLAUDE.md"
guard() { jq -nc --arg c "$1" --arg d "${2:-$R}" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}' | "$HERE/phoenix-gh-guard.sh" >/dev/null 2>&1; echo $?; }
check "gh pr merge frenado" 2 "$(guard 'gh pr merge 7 --squash')"
check "tras cd &&" 2 "$(guard 'cd x && gh pr merge 7')"
check "en segunda línea" 2 "$(guard $'echo a\ngh pr merge 7')"
check "ayuda permitida" 0 "$(guard 'gh pr merge --help')"
check "ayuda para un PR permitida" 0 "$(guard 'gh pr merge 7 --help')"
check "ayuda con una rama en vez de un número" 2 "$(guard 'gh pr merge rama --help')"
check "ayuda en el mensaje de commit" 2 "$(guard 'gh pr merge 7 --body "texto --help aquí"')"
check "opciones después de la ayuda" 2 "$(guard 'gh pr merge 7 --help --squash')"
check "ayuda seguida de una unión" 2 "$(guard 'gh pr merge --help && gh pr merge 7')"
check "texto citado permitido" 0 "$(guard "echo 'gh pr merge'")"
check "gh pr view permitido" 0 "$(guard 'gh pr view 7')"
check "el script de unión permitido" 0 "$(guard '~/.claude/scripts/phoenix-merge.sh 7')"
OTRO=$(mktemp -d); check "repo sin Phoenix" 0 "$(guard 'gh pr merge 1' "$OTRO")"; rm -rf "$OTRO"

echo "fallos: $FAILS"; [ "$FAILS" -eq 0 ]
