#!/usr/bin/env bash
# Inducta Phoenix — Medidor de presión de cuota Claude.
# Presión = (fracción de cuota semanal consumida) / (fracción de la semana transcurrida).
#   < 1.0  -> vas por debajo del ritmo: Claude sin restricción.
#   >= soft_pressure -> proyectado a agotarse antes del reset: Claude baja al final de cada tier.
#   >= hard_pressure -> Claude se excluye salvo que sea el único proveedor del tier.
#
# Uso:
#   phoenix-pressure.sh            -> imprime la presión (stdout) y el detalle (stderr)
#   phoenix-pressure.sh set 73     -> fija el % real de cuota consumida (el que muestra /usage)
#   phoenix-pressure.sh clear      -> borra el override y vuelve a la estimación por tokens
# Override puntual: PHOENIX_PRESSURE=2.0 smart-rescue.sh ...

set -uo pipefail

REGISTRY="${HOME}/.claude/phoenix-models.json"
OVERRIDE="${HOME}/.claude/phoenix-usage.json"
CACHE="${HOME}/.claude/.phoenix-pressure.cache"
CACHE_TTL=600

case "${1:-}" in
  set)
    PCT="${2:-}"
    [ -z "$PCT" ] && { echo "[ERROR] Uso: phoenix-pressure.sh set <pct 0-100>" >&2; exit 1; }
    printf '{"pct_used": %s, "as_of": "%s"}\n' "$PCT" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$OVERRIDE"
    rm -f "$CACHE"
    echo "[PHOENIX] Cuota Claude fijada en ${PCT}% consumido." >&2
    ;;
  clear)
    rm -f "$OVERRIDE" "$CACHE"
    echo "[PHOENIX] Override de cuota eliminado; volviendo a estimación por tokens locales." >&2
    exit 0
    ;;
esac

if [ -n "${PHOENIX_PRESSURE:-}" ]; then
  echo "$PHOENIX_PRESSURE"
  exit 0
fi

[ -f "$REGISTRY" ] || { echo "0"; exit 0; }

# Ventana semanal: desde el último día de reset (dow 1 = lunes) a las 00:00 local.
RESET_DOW=$(jq -r '.quota.weekly_reset_dow // 1' "$REGISTRY")
BUDGET=$(jq -r '.quota.weekly_output_token_budget // 20000000' "$REGISTRY")
NOW=$(date +%s)
DOW=$(date +%u)
SEC_TODAY=$(( $(date +%H) * 3600 + $(date +%M) * 60 + $(date +%S) ))
DAYS_IN=$(( (DOW - RESET_DOW + 7) % 7 ))
WEEK_START=$(( NOW - DAYS_IN * 86400 - SEC_TODAY ))
ELAPSED=$(( NOW - WEEK_START ))

# Caché: medir tokens en cada rescate sería caro y no cambia en minutos.
if [ -f "$CACHE" ]; then
  CACHED_AT=$(cut -d' ' -f1 < "$CACHE" 2>/dev/null || echo 0)
  if [ $(( NOW - CACHED_AT )) -lt "$CACHE_TTL" ]; then
    cut -d' ' -f2 < "$CACHE"
    exit 0
  fi
fi

USED_FRAC=""
SOURCE="tokens-locales"
if [ -f "$OVERRIDE" ]; then
  PCT=$(jq -r '.pct_used // empty' "$OVERRIDE" 2>/dev/null)
  if [ -n "$PCT" ]; then
    USED_FRAC=$(awk -v p="$PCT" 'BEGIN{printf "%.6f", p/100}')
    SOURCE="override /usage (${PCT}%)"
  fi
fi

if [ -z "$USED_FRAC" ]; then
  # ponytail: proxy = output_tokens de los transcripts locales de esta semana.
  # No es la cuota opaca del plan; para el número real usa `phoenix-pressure.sh set <pct>`.
  WS_ISO=$(date -u -r "$WEEK_START" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
        || date -u -d "@$WEEK_START" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)
  TOKENS=$(find "${HOME}/.claude/projects" -name '*.jsonl' -mtime -8 -print0 2>/dev/null \
    | xargs -0 cat 2>/dev/null \
    | jq -R --arg ws "$WS_ISO" \
        'fromjson? // empty | select((.timestamp // "") >= $ws) | (.message.usage.output_tokens // 0)' 2>/dev/null \
    | awk '{s+=$1} END{print s+0}')
  TOKENS=${TOKENS:-0}
  USED_FRAC=$(awk -v t="$TOKENS" -v b="$BUDGET" 'BEGIN{printf "%.6f", (b>0 ? t/b : 0)}')
  SOURCE="tokens-locales (${TOKENS}/${BUDGET})"
fi

PRESSURE=$(awk -v u="$USED_FRAC" -v e="$ELAPSED" 'BEGIN{
  tf = e / 604800; if (tf < 0.02) tf = 0.02;
  printf "%.2f", u / tf
}')

DAYS_LEFT=$(awk -v e="$ELAPSED" 'BEGIN{printf "%.1f", (604800 - e)/86400}')
echo "[PHOENIX-QUOTA] presión=${PRESSURE} | consumido=$(awk -v u="$USED_FRAC" 'BEGIN{printf "%.0f%%", u*100}') | restan ${DAYS_LEFT}d del reset | fuente: ${SOURCE}" >&2

echo "$NOW $PRESSURE" > "$CACHE"
echo "$PRESSURE"
