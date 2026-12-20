#!/usr/bin/env bash
# phoenix-merge.sh <pr> [--squash|--merge|--rebase] [--delete-branch]  (dentro del repo)
set -u
export GIT_NO_REPLACE_OBJECTS=1
die() { echo "phoenix-merge: $*" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd -P) || die "sin ruta propia"
# Manda el directorio actual, no variables heredadas
unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR GH_REPO

pr=${1:-}
# Sólo número: una URL podría apuntar a otro repositorio
[[ $pr =~ ^[0-9]+$ ]] || die "uso: phoenix-merge.sh <número de PR> [--squash|--merge|--rebase] [--delete-branch]"
shift
for flag in "$@"; do
  case "$flag" in
    --squash|--merge|--rebase|--delete-branch) ;;
    *) die "opción no permitida: $flag" ;;
  esac
done

# Todo gh apunta a origin, nunca al repositorio por omisión de gh
url=$(git remote get-url origin) && [ -n "$url" ] || die "sin remoto origin"

json=$(gh pr view "$pr" --json headRefOid,baseRefName -R "$url") || die "gh pr view falló"
head=$(printf '%s' "$json" | jq -er .headRefOid) || die "sin headRefOid"
base=$(printf '%s' "$json" | jq -er .baseRefName) || die "sin baseRefName"
[[ $head =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]] || die "head ilegible: $head"
git check-ref-format "refs/heads/$base" || die "base ilegible: $base"

git fetch -q origin "+refs/heads/$base:refs/remotes/origin/$base" || die "no se pudo traer origin/$base"
base_sha=$(git rev-parse --verify -q "refs/remotes/origin/$base^{commit}") || die "sin origin/$base"

# Misma regla que el pre-push: se le presenta como un push a main
printf 'pr %s refs/heads/main %s\n' "$head" "$base_sha" | "$HERE/phoenix-pre-push.sh" ||
  die "el PR $pr no tiene un PASS que cubra origin/$base"

workflows=$(git ls-tree --full-tree "$head" .github/workflows) || die "no se pudo leer $head"
case "$workflows" in
  "040000 tree "*) gh pr checks "$pr" -R "$url" || die "los checks del PR $pr no pasan" ;;
esac

gh pr merge "$pr" "$@" --match-head-commit "$head" -R "$url"
