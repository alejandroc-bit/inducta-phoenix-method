#!/usr/bin/env bash
# Inducta Phoenix — sesiones en paralelo. Una tarea (<nombre>.md) = una sesión en su propio worktree.
# Uso:  phoenix-fanout.sh <carpeta_de_tareas> [repo]              construye y juzga todas a la vez
#       phoenix-fanout.sh --integrate <carpeta_de_tareas> [repo]  une las que tienen PASS y corre el juez final
# Coachear: deja <nombre>.coach junto a la tarea y vuelve a correr; las que ya tienen PASS se saltan.
# Las tareas no deben tocar los mismos archivos: eso lo reparte el Coach; si se equivoca, sale como conflicto al integrar.
# Pruebas: ~/.claude/scripts/phoenix-fanout-test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
ROUTER="$HERE/smart-rescue.sh"
die() { echo "phoenix-fanout: $*" >&2; exit 1; }
USO="uso: phoenix-fanout.sh [--integrate] <carpeta_de_tareas> [repo]"

MODE=run; [ "${1:-}" = "--integrate" ] && { MODE=integrate; shift; }
[ -d "${1:-}" ] || die "$USO"
TASKS=$(cd "$1" && pwd -P)
REPO=$(git -C "${2:-.}" rev-parse --show-toplevel 2>/dev/null) || die "no es un repositorio git"
cd "$REPO" || exit 1
ls "$TASKS"/*.md >/dev/null 2>&1 || die "no hay tareas (*.md) en $TASKS"
OUTDIR="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)/phoenix/fanout"
mkdir -p "$OUTDIR" || die "no pude crear $OUTDIR"
WT_ROOT="${PHOENIX_WT_ROOT:-$(dirname "$REPO")/$(basename "$REPO")-px}"
names() { for f in "$TASKS"/*.md; do basename "$f" .md; done; }
status() { cat "$OUTDIR/$1.status" 2>/dev/null || echo SIN_CORRER; }

# Una sesión: construir -> commit -> juez. Dos rondas como mucho; después decide el Coach.
one() {
  local name=$1 wt="$WT_ROOT/$1" log="$OUTDIR/$1.log" base prompt round rc
  base=$(cat "$OUTDIR/$name.base")
  mkdir -p "$wt/specs" && cp "$TASKS/$name.md" "$wt/specs/$name.md"
  for round in 1 2; do
    prompt=$(mktemp)
    { cat "$TASKS/$name.md"
      [ -f "$TASKS/$name.coach" ] && { echo; echo "## Nota del Coach"; cat "$TASKS/$name.coach"; }
      [ -f "$OUTDIR/$name.findings" ] && { echo; echo "## Hallazgos del juez: arregla sólo los BLOQUEANTES"; cat "$OUTDIR/$name.findings"; }
    } > "$prompt"
    "$ROUTER" BUILDER "$prompt" "$wt" >>"$log" 2>&1
    rm -f "$prompt"
    git -C "$wt" add -A && git -C "$wt" commit -qm "px/$name: ronda $round" >>"$log" 2>&1
    # Cada corrida del fanout es una decisión del Coach: la primera ronda reinicia el tope del router.
    PHOENIX_BASE="$base" PHOENIX_ROUNDS_RESET=$((round == 1)) "$ROUTER" REVIEWER "$wt/specs/$name.md" "$wt" >"$OUTDIR/$name.findings.new" 2>>"$log"
    rc=$?
    [ -s "$OUTDIR/$name.findings.new" ] && mv "$OUTDIR/$name.findings.new" "$OUTDIR/$name.findings" || rm -f "$OUTDIR/$name.findings.new"
    case $rc in
      0) echo PASS > "$OUTDIR/$name.status"; rm -f "$OUTDIR/$name.findings"; return ;;
      3) ;;
      *) break ;;   # sin veredicto (cuota, error): no tiene caso otra ronda
    esac
  done
  echo FAIL > "$OUTDIR/$name.status"
}

if [ "$MODE" = run ]; then
  BASE=$(git rev-parse HEAD)
  for name in $(names); do
    [ "$(status "$name")" = PASS ] && continue
    # ponytail: los worktrees se crean uno por uno (git bloquea el repo al crearlos); lo lento, que es el modelo, va en paralelo.
    if [ ! -d "$WT_ROOT/$name" ]; then
      git worktree add -q -b "px/$name" "$WT_ROOT/$name" "$BASE" || die "no pude crear el worktree de $name"
      echo "$BASE" > "$OUTDIR/$name.base"
    fi
    one "$name" &
  done
  wait
  RC=0
  for name in $(names); do
    printf '%-32s %s\n' "$name" "$(status "$name")"
    [ "$(status "$name")" = PASS ] || RC=3
  done
  [ $RC -eq 0 ] || echo "Hallazgos y bitácoras: $OUTDIR/<tarea>.findings y .log. Para corregir el rumbo: <tarea>.coach junto a la tarea y vuelve a correr." >&2
  exit $RC
fi

# --integrate
[ -z "$(git status --porcelain --untracked-files=no)" ] || die "hay cambios sin commit en $REPO"
for name in $(names); do [ "$(status "$name")" = PASS ] || die "$name no tiene PASS ($(status "$name"))"; done
[ -f "$OUTDIR/integrate.base" ] || git rev-parse HEAD > "$OUTDIR/integrate.base"
START=$(cat "$OUTDIR/integrate.base")
for name in $(names); do
  git merge -q --no-ff -m "integra px/$name" "px/$name" ||
    die "conflicto al integrar px/$name: resuélvelo y haz commit (o git merge --abort) y vuelve a correr --integrate"
done
# La línea de nivel propia evita que una sola tarea Trivial deje la integración sin juez final.
mkdir -p specs && { printf 'Nivel: Completo\n\n'; cat "$TASKS"/*.md; } > specs/_integracion.md
git add specs/_integracion.md && { git diff --cached --quiet || git commit -qm "integra: contrato conjunto"; }
PHOENIX_BASE="$START" PHOENIX_ROUNDS_RESET=1 "$ROUTER" REVIEWER specs/_integracion.md "$REPO"
RC=$?
if [ $RC -eq 0 ]; then
  rm -f "$OUTDIR/integrate.base"
  echo "Integrado con PASS. Para limpiar: git worktree remove <ruta> y git branch -d px/<tarea> (worktrees en $WT_ROOT)." >&2
fi
exit $RC
