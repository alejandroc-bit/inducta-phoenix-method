#!/usr/bin/env bash
# Cuerpo del hook pre-push: a main/master sólo llega lo que tiene PASS de REVIEWER.
# No se limpian GIT_DIR y compañía: git los pone al correr el hook.
set -u
export GIT_NO_REPLACE_OBJECTS=1
die() { echo "phoenix: push rechazado: $*" >&2; exit 1; }
sha_ok() { [[ $1 =~ ^([0-9a-f]{40}|[0-9a-f]{64})$ ]]; }

common=$(git rev-parse --git-common-dir) || die "no es un repositorio git"

# La referencia local puede contener espacios.
while read -r -a fields || [ -n "${fields[0]:-}" ]; do
  n=${#fields[@]}
  (( n >= 4 )) || die "línea ilegible"
  local_sha=${fields[n-3]} remote_ref=${fields[n-2]} remote_sha=${fields[n-1]}
  case "$remote_ref" in
    refs/heads/main|refs/heads/master) ;;
    *) continue ;;
  esac
  sha_ok "$local_sha" && sha_ok "$remote_sha" || die "sha ilegible"
  [[ $local_sha =~ ^0+$ ]] && die "no se borra $remote_ref"
  [[ $remote_sha =~ ^0+$ ]] && continue   # crear la rama
  commit=$(git rev-parse --verify -q "$local_sha^{commit}") || die "$local_sha no es un commit"
  record="$common/phoenix/pass-$commit"
  if [ ! -f "$record" ]; then
    # Mismo cambio en otro commit (rebase limpio, mensaje corregido): vale el PASS del parche ya juzgado.
    mb=$(git merge-base "$remote_sha" "$commit") || die "sin PASS para $commit"
    pid=$(git diff "$mb" "$commit" | git patch-id --stable | cut -d' ' -f1)
    record="$common/phoenix/patch-$pid"
    [ -n "$pid" ] && [ -f "$record" ] || die "sin PASS para $commit"
  fi
  base=$(sed -n 's/^base=//p' "$record") || die "no se pudo leer $record"
  sha_ok "$base" || die "base ilegible en $record"
  git merge-base --is-ancestor "$base" "$remote_sha" ||
    die "el PASS de $commit no cubre lo que falta en $remote_ref (base $base)"
done
exit 0
