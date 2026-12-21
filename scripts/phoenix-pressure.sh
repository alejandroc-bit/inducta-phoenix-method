#!/usr/bin/env bash
# Inducta Phoenix — Medidor de presión de cuota por proveedor (claude, codex, gemini).
# Presión = (fracción de cuota semanal consumida) / max(0.02, fracción de la semana transcurrida).
#   < 1.0  -> vas por debajo del ritmo semanal.
#   >= soft_pressure -> penalizado en el puntaje del tier.
#   >= hard_pressure -> excluido del tier salvo que no quede ningún proveedor.
#
# Uso:
#   phoenix-pressure.sh [claude|codex|gemini]         -> imprime la presión (stdout) y el detalle (stderr); sin arg = claude
#   phoenix-pressure.sh set [proveedor] <pct 0-100>   -> fija el % real de cuota consumida (sin proveedor = claude)
#   phoenix-pressure.sh clear [proveedor]             -> borra todo el override o sólo el de ese proveedor
# Override puntual: PHOENIX_PRESSURE_<CLAUDE|CODEX|GEMINI>=... (PHOENIX_PRESSURE sigue valiendo para claude)

set -uo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd -P)
PHOENIX_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)
REGISTRY="${PHOENIX_ROOT}/phoenix-models.json"
OVERRIDE="${PHOENIX_ROOT}/phoenix-usage.json"
LEDGER="${PHOENIX_LEDGER:-${PHOENIX_ROOT}/cache/phoenix-ledger.tsv}"
CACHE_TTL=600

valid_provider() {
  case "$1" in
    claude|codex|gemini) return 0 ;;
    *) return 1 ;;
  esac
}

cache_for() {
  if [ "$1" = "claude" ]; then
    echo "${PHOENIX_ROOT}/.phoenix-pressure.cache"
  else
    echo "${PHOENIX_ROOT}/.phoenix-pressure.cache.$1"
  fi
}

clear_caches() {
  rm -f "$(cache_for claude)" "$(cache_for codex)" "$(cache_for gemini)"
}

is_num() {
  awk -v v="$1" 'BEGIN{exit !(v ~ /^[0-9]+(\.[0-9]+)?$/)}'
}

PROVIDER="claude"
case "${1:-}" in
  "")
    PROVIDER="claude"
    ;;
  claude|codex|gemini)
    PROVIDER="$1"
    ;;
  set)
    if valid_provider "${2:-}"; then
      PROVIDER="$2"
      PCT="${3:-}"
    else
      PROVIDER="claude"
      PCT="${2:-}"
    fi
    if [ -z "$PCT" ] || ! is_num "$PCT"; then
      echo "[ERROR] Uso: phoenix-pressure.sh set [claude|codex|gemini] <pct 0-100>" >&2
      exit 1
    fi
    NOW_ISO=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    EXISTING='{}'
    if [ -f "$OVERRIDE" ]; then
      EXISTING=$(jq -c 'if type == "object" and has("pct_used") and (has("claude") | not) then {claude: {pct_used: .pct_used, as_of: (.as_of // null)}} elif type == "object" then . else {} end' "$OVERRIDE" 2>/dev/null || echo '{}')
      [ -n "$EXISTING" ] || EXISTING='{}'
    fi
    mkdir -p "$(dirname "$OVERRIDE")"
    TMP_OVR=$(mktemp "$(dirname "$OVERRIDE")/.phoenix-usage.XXXXXX") || exit 1
    if jq --arg p "$PROVIDER" --argjson pct "$PCT" --arg ts "$NOW_ISO" \
         '.[$p] = {pct_used: $pct, as_of: $ts}' <<< "$EXISTING" > "$TMP_OVR"; then
      mv -f "$TMP_OVR" "$OVERRIDE"
    else
      rm -f "$TMP_OVR"
      echo "[ERROR] No pude guardar el override en $OVERRIDE" >&2
      exit 1
    fi
    clear_caches
    echo "[PHOENIX] Cuota ${PROVIDER} fijada en ${PCT}% consumido." >&2
    ;;
  clear)
    if [ -z "${2:-}" ]; then
      rm -f "$OVERRIDE"
      clear_caches
      echo "[PHOENIX] Override de cuota eliminado; volviendo a estimación por tokens locales." >&2
      exit 0
    fi
    if ! valid_provider "$2"; then
      echo "[ERROR] Uso: phoenix-pressure.sh clear [claude|codex|gemini]" >&2
      exit 1
    fi
    PROVIDER="$2"
    if [ -f "$OVERRIDE" ]; then
      UPDATED=$(jq -c --arg p "$PROVIDER" '
        (if type == "object" and has("pct_used") and (has("claude") | not) then {claude: {pct_used: .pct_used, as_of: (.as_of // null)}} elif type == "object" then . else {} end)
        | del(.[$p])
      ' "$OVERRIDE" 2>/dev/null || echo '{}')
      if [ -z "$UPDATED" ] || [ "$UPDATED" = "{}" ]; then
        rm -f "$OVERRIDE"
      else
        TMP_OVR=$(mktemp "$(dirname "$OVERRIDE")/.phoenix-usage.XXXXXX") || exit 1
        printf '%s\n' "$UPDATED" > "$TMP_OVR" && mv -f "$TMP_OVR" "$OVERRIDE"
      fi
    fi
    clear_caches
    echo "[PHOENIX] Override de cuota ${PROVIDER} eliminado; volviendo a estimación local." >&2
    exit 0
    ;;
  *)
    echo "[ERROR] Proveedor inválido: $1 (usa claude|codex|gemini)" >&2
    exit 1
    ;;
esac

# Fuente (a): variable de entorno puntual
case "$PROVIDER" in
  claude)
    if [ -n "${PHOENIX_PRESSURE_CLAUDE:-}" ]; then echo "$PHOENIX_PRESSURE_CLAUDE"; exit 0; fi
    if [ -n "${PHOENIX_PRESSURE:-}" ]; then echo "$PHOENIX_PRESSURE"; exit 0; fi
    ;;
  codex)
    if [ -n "${PHOENIX_PRESSURE_CODEX:-}" ]; then echo "$PHOENIX_PRESSURE_CODEX"; exit 0; fi
    ;;
  gemini)
    if [ -n "${PHOENIX_PRESSURE_GEMINI:-}" ]; then echo "$PHOENIX_PRESSURE_GEMINI"; exit 0; fi
    ;;
esac

[ -f "$REGISTRY" ] || { echo "0"; exit 0; }

CACHE=$(cache_for "$PROVIDER")
NOW=$(date +%s)

# Sólo se cachea claude con dato real (leer transcripts es caro). Un neutral depende de los otros
# proveedores y de variables de entorno: cachearlo envenena las siguientes llamadas.
if [ "$PROVIDER" = "claude" ]; then
  if [ -f "$CACHE" ]; then
    CACHED_AT=$(cut -d' ' -f1 < "$CACHE" 2>/dev/null || echo 0)
    if [ $(( NOW - CACHED_AT )) -lt "$CACHE_TTL" ]; then
      cut -d' ' -f2 < "$CACHE"
      exit 0
    fi
  fi
fi

# Ventana semanal: desde el último día de reset (dow 1 = lunes) a las 00:00 local.
RESET_DOW=$(jq -r '.quota.weekly_reset_dow // 1' "$REGISTRY")
BUDGET=$(jq -r --arg p "$PROVIDER" '.quota.providers[$p].weekly_output_token_budget // .quota.weekly_output_token_budget // 20000000' "$REGISTRY")
DOW=$(date +%u)
SEC_TODAY=$(( 10#$(date +%H) * 3600 + 10#$(date +%M) * 60 + 10#$(date +%S) ))
DAYS_IN=$(( (DOW - RESET_DOW + 7) % 7 ))
WEEK_START=$(( NOW - DAYS_IN * 86400 - SEC_TODAY ))
ELAPSED=$(( NOW - WEEK_START ))

# Sólo codex: último evento rate_limits semanal vigente del rollout más reciente (sólo tail).
CODEX_RL_PCT=""
CODEX_RL_RESET=""
if [ "$PROVIDER" = "codex" ] && [ -d "${HOME}/.codex/sessions" ]; then
  # mtime + ruta: GNU stat (Linux) usa -c; BSD (macOS) usa -f.
  if stat -c %Y / >/dev/null 2>&1; then STAT_ARGS=(-c '%Y %n'); else STAT_ARGS=(-f '%m %N'); fi
  LATEST_ROLLOUT=$(find "${HOME}/.codex/sessions" -type f -name 'rollout-*.jsonl' -exec stat "${STAT_ARGS[@]}" {} + 2>/dev/null \
    | sort -rn | head -n 1 | cut -d' ' -f2-)
  if [ -n "$LATEST_ROLLOUT" ] && [ -f "$LATEST_ROLLOUT" ]; then
    RL_LINE=$(tail -n 200 "$LATEST_ROLLOUT" 2>/dev/null \
      | grep '"rate_limits"' \
      | tail -n 1 \
      | jq -R -r 'fromjson? // empty
          | (.payload.rate_limits // .rate_limits // empty)
          | select(type == "object")
          | (.primary, .secondary)
          | select(type == "object"
              and (.used_percent | type) == "number"
              and (.window_minutes | type) == "number"
              and (.resets_at | type) == "number"
              and .window_minutes >= 10000 and .window_minutes <= 10160)
          | "\(.used_percent) \(.window_minutes) \(.resets_at)"' 2>/dev/null \
      | head -n 1)
    if [ -n "$RL_LINE" ]; then
      read -r RL_PCT RL_WIN RL_RESET <<< "$RL_LINE"
      if awk -v w="$RL_WIN" -v r="$RL_RESET" -v n="$NOW" 'BEGIN{exit !(w >= 10000 && w <= 10160 && r > n)}'; then
        CODEX_RL_PCT="$RL_PCT"
        CODEX_RL_RESET="$RL_RESET"
        ELAPSED=$(awk -v r="$CODEX_RL_RESET" -v n="$NOW" 'BEGIN{printf "%.0f", 604800 - (r - n)}')
      fi
    fi
  fi
fi

USED_FRAC=""
SOURCE=""
FALLBACK_LEDGER=0
REAL_DATA=1

# Fuente (b): override manual en phoenix-usage.json (formato por proveedor o plano viejo = claude).
if [ -f "$OVERRIDE" ]; then
  PCT=$(jq -r --arg p "$PROVIDER" '
    if type == "object" then
      (.[$p].pct_used // (if $p == "claude" then .pct_used else empty end)) // empty
    else empty end
  ' "$OVERRIDE" 2>/dev/null)
  if [ -n "$PCT" ] && is_num "$PCT"; then
    USED_FRAC=$(awk -v p="$PCT" 'BEGIN{printf "%.6f", p/100}')
    SOURCE="override /usage (${PCT}%)"
  fi
fi

# Fuente (c): sólo codex, evento rate_limits del rollout más reciente.
if [ -z "$USED_FRAC" ] && [ "$PROVIDER" = "codex" ] && [ -n "$CODEX_RL_PCT" ]; then
  USED_FRAC=$(awk -v p="$CODEX_RL_PCT" 'BEGIN{printf "%.6f", p/100}')
  SOURCE="codex-rollout (${CODEX_RL_PCT}%)"
fi

# Fuente (d): proxy local.
if [ -z "$USED_FRAC" ]; then
  if [ "$PROVIDER" = "claude" ]; then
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
    if ! awk -v t="$TOKENS" 'BEGIN{exit !(t+0 > 0)}'; then
      [ "${PHOENIX_NO_NEUTRAL:-0}" = "1" ] && exit 0
      REAL_DATA=0
    fi
    USED_FRAC=$(awk -v t="$TOKENS" -v b="$BUDGET" 'BEGIN{printf "%.6f", (b>0 ? t/b : 0)}')
    SOURCE="tokens-locales (${TOKENS}/${BUDGET})"
  else
    if [ "${PHOENIX_NO_NEUTRAL:-0}" = "1" ]; then
      # Consulta interna para neutral: el ledger no es dato real; no aporta ni cachea.
      exit 0
    fi
    TOKENS=0
    if [ -f "$LEDGER" ]; then
      TOKENS=$(awk -F'\t' -v p="$PROVIDER" -v ws="$WEEK_START" \
        '$1+0 >= ws && $2 == p { s += ($4+0) } END { printf "%.0f", (s+0)/4 }' "$LEDGER" 2>/dev/null)
      TOKENS=${TOKENS:-0}
    fi
    USED_FRAC=$(awk -v t="$TOKENS" -v b="$BUDGET" 'BEGIN{printf "%.6f", (b>0 ? t/b : 0)}')
    SOURCE="ledger-local (${TOKENS}/${BUDGET})"
    FALLBACK_LEDGER=1
    REAL_DATA=0
  fi
fi

PRESSURE=$(awk -v u="$USED_FRAC" -v e="$ELAPSED" 'BEGIN{
  tf = e / 604800; if (tf < 0.02) tf = 0.02;
  printf "%.2f", u / tf
}')

# Si cayó al ledger (no es dato real), usar max(ledger, promedio de los otros con dato real).
if [ "$FALLBACK_LEDGER" = "1" ]; then
  SELF="${SCRIPT_DIR}/$(basename "${BASH_SOURCE[0]:-$0}")"
  N_SUM="0"
  N_CNT=0
  N_FROM=""
  for other in claude codex gemini; do
    [ "$other" = "$PROVIDER" ] && continue
    OP=$(PHOENIX_NO_NEUTRAL=1 bash "$SELF" "$other" 2>/dev/null || true)
    if [ -n "$OP" ] && is_num "$OP"; then
      N_SUM=$(awk -v s="$N_SUM" -v v="$OP" 'BEGIN{printf "%.6f", s + v}')
      N_CNT=$((N_CNT + 1))
      N_FROM="${N_FROM:+${N_FROM},}${other}"
    fi
  done
  if [ "$N_CNT" -gt 0 ]; then
    NEUTRAL=$(awk -v s="$N_SUM" -v c="$N_CNT" 'BEGIN{printf "%.2f", s / c}')
    if awk -v n="$NEUTRAL" -v p="$PRESSURE" 'BEGIN{exit !(n > p)}'; then
      SOURCE="neutral de ${N_FROM} (${NEUTRAL}; ledger=${PRESSURE} [${TOKENS}/${BUDGET}])"
      PRESSURE="$NEUTRAL"
    fi
  fi
fi

DAYS_LEFT=$(awk -v e="$ELAPSED" 'BEGIN{printf "%.1f", (604800 - e)/86400}')
if [ "$PROVIDER" = "claude" ]; then
  echo "[PHOENIX-QUOTA] presión=${PRESSURE} | consumido=$(awk -v u="$USED_FRAC" 'BEGIN{printf "%.0f%%", u*100}') | restan ${DAYS_LEFT}d del reset | fuente: ${SOURCE}" >&2
else
  echo "[PHOENIX-QUOTA:${PROVIDER}] presión=${PRESSURE} | consumido=$(awk -v u="$USED_FRAC" 'BEGIN{printf "%.0f%%", u*100}') | restan ${DAYS_LEFT}d del reset | fuente: ${SOURCE}" >&2
fi

if [ "$PROVIDER" = "claude" ] && [ "$REAL_DATA" = "1" ]; then
  mkdir -p "$(dirname "$CACHE")" 2>/dev/null
  echo "$NOW $PRESSURE" > "$CACHE" 2>/dev/null || true
fi
echo "$PRESSURE"
