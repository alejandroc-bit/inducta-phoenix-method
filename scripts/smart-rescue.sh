#!/usr/bin/env bash
# Inducta Phoenix — Model-Agnostic Router & Failover
# Uso:  smart-rescue.sh <SCOUT|WORKER|BUILDER|ARCHITECT|FRONTIER|LONG_CONTEXT|SECURITY> <prompt_file> [work_dir]
#       smart-rescue.sh REVIEWER <spec commiteado | -> [work_dir]     ('-' = trivial: los mensajes de commit)
# REVIEWER: juzga HEAD contra PHOENIX_BASE (def. origin/HEAD, origin/main o main) en una copia desechable.
#           Autor = lo que el router vio escribir en la rama + PHOENIX_AUTHOR. Salida: 0=PASS, 3=FAIL, 4=tope de rondas (PHOENIX_MAX_ROUNDS, def. 2).
# Pruebas: ~/.claude/scripts/phoenix-test.sh

set -uo pipefail
# Variables de git heredadas apuntarían el checkout y la limpieza del juez a la carpeta real.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_NAMESPACE

TIER="${1:-FRONTIER}"
PROMPT_FILE="${2:-}"
WORK_DIR="${3:-$(pwd)}"
REGISTRY="${HOME}/.claude/phoenix-models.json"
die() { echo "[ERROR] $*" >&2; exit 1; }

# Proveedor que acaba de quedarse sin cuota: se salta un rato en vez de perder el intento cada vez.
COOL_DIR="${PHOENIX_COOLDOWN_DIR:-$HOME/.claude/cache}"
COOL_MIN=${PHOENIX_COOLDOWN_MIN:-30}
cooling() { [ -n "$(find "$COOL_DIR/phoenix-cooldown-$1" -mmin "-$COOL_MIN" 2>/dev/null)" ]; }
mark_quota() {  # $1 = proveedor; lee $OUT y $ERRLOG del intento que falló
  # ponytail: firma por texto. Una respuesta larga que hable de cuotas no cuenta (sólo <=3 líneas o stderr).
  { [ "$(echo "$OUT" | wc -l)" -le 3 ] && echo "$OUT"; tail -5 "$ERRLOG" 2>/dev/null; } |
    grep -qiE 'insufficient_quota|RESOURCE_EXHAUSTED|rate_limit_error|quota reached|usage limit' || return 0
  mkdir -p "$COOL_DIR" && touch "$COOL_DIR/phoenix-cooldown-$1"
  echo "[CUOTA] $1 sin cuota: se salta durante ${COOL_MIN} min." >&2
}

[ -f "$REGISTRY" ] || die "Falta phoenix-models.json."

ERRLOG=""; REPO_TOP=""; COPY=""; COPY_ROOT=""
cleanup() {
  [ -n "$ERRLOG" ] && rm -f "$ERRLOG"
  # Sólo se borra el temporal que este proceso creó.
  [ -n "$COPY_ROOT" ] && { git -C "$REPO_TOP" worktree remove --force "$COPY" >/dev/null 2>&1; rm -rf "$COPY_ROOT"; }
}
trap cleanup EXIT

# 1. Control de profundidad para subsesiones anidadas seguras
MAX_DEPTH=$(jq -r '.max_depth // 3' "$REGISTRY")
CURRENT_DEPTH="${PHOENIX_DEPTH:-0}"
if [ "$CURRENT_DEPTH" -ge "$MAX_DEPTH" ] && [ "$TIER" != "FRONTIER" ] && [ "$TIER" != "SECURITY" ] && [ "$TIER" != "REVIEWER" ]; then
  echo "[GUARDRAIL] Profundidad máxima ($MAX_DEPTH) alcanzada. Resuelve localmente sin abrir nuevas subsesiones." >&2
  exit 2
fi
export PHOENIX_DEPTH=$((CURRENT_DEPTH + 1))

if [ "$TIER" != "REVIEWER" ]; then
  [ -f "$PROMPT_FILE" ] || die "Falta el archivo de prompt."
  PROMPT_FILE="$(cd "$(dirname "$PROMPT_FILE")" && pwd -P)/$(basename "$PROMPT_FILE")"
fi
cd "$WORK_DIR" || exit 1

# Árbol sucio: todo lo versionado cuenta; del grafo sólo se ignora lo no versionado.
dirty() {
  git -C "$REPO_TOP" status --porcelain --untracked-files=no
  git -C "$REPO_TOP" ls-files --others --exclude-standard -- . ':(exclude)graphify-out'
}
# Huella del CONTENIDO del árbol (incluye lo no versionado), para saber si un candidato escribió algo.
snapshot() {
  local top idx
  top=$(git rev-parse --show-toplevel) && idx=$(mktemp) || return
  cp "$(git rev-parse --git-dir)/index" "$idx" 2>/dev/null || rm -f "$idx"
  git rev-parse HEAD
  GIT_INDEX_FILE="$idx" git -C "$top" add -A >/dev/null 2>&1
  GIT_INDEX_FILE="$idx" git -C "$top" write-tree
  rm -f "$idx"
}

STATE=""; BRANCH=""
if git rev-parse --git-dir >/dev/null 2>&1; then
  STATE="$(cd "$(git rev-parse --git-common-dir)" && pwd -P)/phoenix"
  BRANCH=$( (git symbolic-ref --short -q HEAD || echo detached) | sed 's|%|%25|g; s|/|%2F|g')
fi

if [ "$TIER" = "REVIEWER" ]; then
  # 2a. El contrato y el código salen de lo commiteado, no de lo que diga quien llama.
  [ -n "$STATE" ] || die "REVIEWER necesita un repositorio git."
  REPO_TOP=$(git rev-parse --show-toplevel)
  SPEC_ABS=""
  if [ "$PROMPT_FILE" != "-" ]; then
    [ -f "$PROMPT_FILE" ] || die "No existe el spec: $PROMPT_FILE"
    SPEC_ABS="$(cd "$(dirname "$PROMPT_FILE")" && pwd -P)/$(basename "$PROMPT_FILE")"
  fi
  [ -z "$(dirty)" ] || die "Hay cambios sin commit: se revisa un commit, no la carpeta."
  HEAD_SHA=$(git rev-parse HEAD)
  BASE="${PHOENIX_BASE:-}"
  if [ -z "$BASE" ]; then
    for ref in origin/HEAD origin/main main master; do
      git rev-parse --verify -q "$ref" >/dev/null && { BASE="$ref"; break; }
    done
  fi
  BASE_SHA=$(git merge-base "$BASE" HEAD 2>/dev/null) || die "No pude resolver la base '$BASE'."
  [ "$BASE_SHA" != "$HEAD_SHA" ] || die "Nada que revisar: HEAD ya está en la base."
  # Huella del cambio: el PASS sobrevive a un rebase limpio o a corregir un mensaje (lo lee phoenix-pre-push.sh).
  PATCH_ID=$(git diff "$BASE_SHA" "$HEAD_SHA" | git patch-id --stable | cut -d' ' -f1)
  if [ -n "$SPEC_ABS" ]; then
    [ ! -L "$SPEC_ABS" ] || die "El spec no puede ser un enlace."
    SPEC_REL=$(git --literal-pathspecs -C "$REPO_TOP" -c core.quotepath=off ls-files --full-name --error-unmatch "$SPEC_ABS" 2>/dev/null) || die "El spec debe estar commiteado en el repo."
    SPEC_HASH=$(git rev-parse --verify -q "HEAD:$SPEC_REL") || die "No pude leer el spec en HEAD."
    CONTRACT=$(git show "HEAD:$SPEC_REL") && [ -n "$CONTRACT" ] || die "El spec está vacío o no se puede leer."
  else
    SPEC_HASH="trivial"
    CONTRACT=$(git log --format='- %s%n%b' "$BASE_SHA..HEAD")
  fi
  RULES=$(cat "${HOME}/.claude/phoenix-reviewer.md") && [ -n "$RULES" ] || die "Falta phoenix-reviewer.md."
  PROMPT="$RULES

Base: $BASE_SHA
Commit a juzgar: $HEAD_SHA

## Contrato
$CONTRACT"
  # Ronda siguiente: el juez verifica lo que ya se objetó en vez de escarbar de cero.
  PRIOR="$STATE/fail-$BRANCH"
  PRIOR_SHA=$(sed -n 1p "$PRIOR" 2>/dev/null)
  if [ -n "$PRIOR_SHA" ] && [ "$PRIOR_SHA" != "$HEAD_SHA" ] && git merge-base --is-ancestor "$PRIOR_SHA" HEAD 2>/dev/null; then
    PROMPT="$PROMPT

## Ronda de verificación
Un juez anterior revisó $PRIOR_SHA y dio FAIL con lo de abajo. Primero confirma, uno por uno, si cada BLOQUEANTE quedó arreglado (\`git diff $PRIOR_SHA HEAD\`). Hallazgos nuevos sólo si los introdujo ese arreglo o si son BLOQUEANTES evidentes; no reabras lo que el juez anterior ya dio por bueno.

$(sed 1d "$PRIOR" | head -c 12000)"
  fi
else
  # 2b. Principios para quien escribe (Codex y Gemini no cargan los plugins de Claude).
  PROMPT=$(cat "$PROMPT_FILE")
  if { [ "$TIER" = "WORKER" ] || [ "$TIER" = "BUILDER" ]; } && [ "${PHOENIX_DRY_RUN:-0}" != "1" ]; then
    PRINCIPLES=$(cat "${HOME}/.claude/phoenix-principles.md") || die "Falta phoenix-principles.md."
    PROMPT="$PRINCIPLES

$PROMPT"
  fi
  # 3. Enrutamiento automático a LONG_CONTEXT si supera el umbral de tokens
  THRESHOLD=$(jq -r '.long_context_threshold_tokens // 180000' "$REGISTRY")
  TOKEN_ESTIMATE=$(( $(wc -c < "$PROMPT_FILE") / 4 ))
  if [ "$TOKEN_ESTIMATE" -gt "$THRESHOLD" ] && [ "$TIER" != "SECURITY" ]; then
    echo "[ROUTER] Contexto masivo (~${TOKEN_ESTIMATE} tok). Promoviendo a TIER=LONG_CONTEXT." >&2
    TIER="LONG_CONTEXT"
  fi
fi

# 4. Reordenamiento adaptativo por presión de cuota de cada proveedor (claude, codex, gemini).
#    puntaje(i) = i*W + P + (P>=soft ? 10 : 0); se excluyen P >= hard salvo que no quede ninguno.
case "$0" in /*) PRESSURE_BIN="$(dirname "$0")/phoenix-pressure.sh" ;; *) PRESSURE_BIN="${HOME}/.claude/scripts/phoenix-pressure.sh" ;; esac
SOFT=$(jq -r '.quota.soft_pressure // 1.0' "$REGISTRY")
HARD=$(jq -r '.quota.hard_pressure // 1.5' "$REGISTRY")
RANK_WEIGHT=$(jq -r '.quota.rank_weight // 0.3' "$REGISTRY")
IS_ORCH=$(jq -r --arg t "$TIER" '[(.quota.orchestrator_tiers // ["ARCHITECT","FRONTIER"])[] | select(. == $t)] | length' "$REGISTRY")

PRESSURES_JSON="{}"
P_LOG=""
P_DRY=""
for p in $(jq -r --arg t "$TIER" '[(.tiers[$t] // [])[].provider] | unique[]' "$REGISTRY"); do
  if [ "$IS_ORCH" -gt 0 ] && [ "$p" = "claude" ]; then
    pv="0"
  else
    pv=$("$PRESSURE_BIN" "$p" 2>/dev/null || echo 0)
    pv=$(awk -v v="$pv" 'BEGIN{if (v ~ /^([0-9]+(\.[0-9]+)?|\.[0-9]+)$/) printf "%s", (v ~ /^\./ ? "0" v : v); else printf "0"}')
  fi
  PRESSURES_JSON=$(jq -cn --argjson obj "$PRESSURES_JSON" --arg k "$p" --argjson v "$pv" '$obj + {($k): $v}')
  P_LOG="${P_LOG:+$P_LOG }${p}=${pv}"
  P_DRY="${P_DRY:+$P_DRY,}${p}:${pv}"
done

CANDIDATES=$(jq -c \
  --arg t "$TIER" \
  --argjson p "$PRESSURES_JSON" \
  --argjson w "$RANK_WEIGHT" \
  --argjson soft "$SOFT" \
  --argjson hard "$HARD" '
  (.tiers[$t] // [])
  | to_entries
  | map(. + {p: ($p[.value.provider] // 0)})
  | (map(select(.p < $hard))) as $kept
  | (if ($kept | length) > 0 then $kept else . end)
  | sort_by([((.key * $w + .p + (if .p >= $soft then 10 else 0 end)) * 1000000 | round), .key])
  | .[].value
' "$REGISTRY")

ORIG_ORDER=$(jq -r --arg t "$TIER" '[(.tiers[$t] // [])[].provider] | join(",")' "$REGISTRY")
FINAL_ORDER=$(echo "$CANDIDATES" | jq -rs '[.[].provider] | join(",")')
if [ "$FINAL_ORDER" != "$ORIG_ORDER" ]; then
  echo "[QUOTA] ${P_LOG} | orden $TIER: ${FINAL_ORDER}" >&2
else
  echo "[QUOTA] ${P_LOG}" >&2
fi

# 5. Nadie se califica a sí mismo: el juez es SIEMPRE un proceso fresco, sin la conversación de quien escribió.
#    Puede compartir modelo o proveedor con el autor (Alejandro, 20 dic 2026); manda el orden del tier.
#    PHOENIX_AUTHOR ya no hace falta; se acepta por compatibilidad.
if [ "$TIER" = "REVIEWER" ]; then
  case "${PHOENIX_AUTHOR:-}" in ""|claude|codex|gemini) ;; *) die "PHOENIX_AUTHOR inválido: $PHOENIX_AUTHOR" ;; esac
fi

AVAIL=$(echo "$CANDIDATES" | while IFS= read -r e; do cooling "$(echo "$e" | jq -r .provider)" || echo "$e"; done)
if [ -n "$AVAIL" ] && [ "$AVAIL" != "$CANDIDATES" ]; then
  echo "[CUOTA] Se saltan los proveedores en enfriamiento." >&2
  CANDIDATES=$AVAIL
fi

# Inspección sin gastar cuota: PHOENIX_DRY_RUN=1 imprime la cadena resuelta y sale.
if [ "${PHOENIX_DRY_RUN:-0}" = "1" ]; then
  echo "TIER=$TIER PRESSURE=$P_DRY"
  echo "$CANDIDATES" | jq -r '"  -> \(.provider):\(.model) (\(.effort))"'
  exit 0
fi

# 6. El juez trabaja en una copia desechable del commit; la carpeta real no se toca.
if [ "$TIER" = "REVIEWER" ]; then
  # Tope de rondas: tras N FAIL seguidos el juez ya no corre; decide el Coach (FRONTIER) o Alejandro.
  MAX_ROUNDS=${PHOENIX_MAX_ROUNDS:-2}
  [ "${PHOENIX_ROUNDS_RESET:-0}" = "1" ] && rm -f "$STATE/rounds-$BRANCH"
  ROUNDS=$(cat "$STATE/rounds-$BRANCH" 2>/dev/null || echo 0)
  if [ "$ROUNDS" -ge "$MAX_ROUNDS" ]; then
    echo "[TOPE] $ROUNDS FAIL seguidos en esta rama: no se llama a otro juez. Abajo, los hallazgos del último. Confirma cada BLOQUEANTE y decide; para otra ronda: PHOENIX_ROUNDS_RESET=1." >&2
    sed 1d "$STATE/fail-$BRANCH" 2>/dev/null
    exit 4
  fi
  COPY_ROOT=$(mktemp -d) && [ -d "$COPY_ROOT" ] || die "No pude crear el temporal de revisión."
  COPY="$COPY_ROOT/copia"
  git worktree add -q --detach "$COPY" "$HEAD_SHA" || die "No pude crear la copia de revisión."
  # Dependencias ya instaladas, CLONADAS: lo que el juez escriba no llega a las reales.
  (cd "$REPO_TOP" && find . -maxdepth 3 \( -name node_modules -o -name .venv \) -prune -print) | while IFS= read -r dep; do
    mkdir -p "$COPY/$(dirname "$dep")"
    [ -e "$COPY/$dep" ] || cp -Rc "$REPO_TOP/${dep#./}" "$COPY/$dep" 2>/dev/null || cp -R "$REPO_TOP/${dep#./}" "$COPY/$dep"
  done
  cd "$COPY" || exit 1
  if [ -d "$REPO_TOP/graphify-out" ]; then
    graphify update . >/dev/null 2>&1 || echo "[ROUTER] No se pudo generar el grafo." >&2
  fi
fi

ERRLOG=$(mktemp) || die "No pude crear un temporal."

while IFS= read -r entry; do
  PROVIDER=$(echo "$entry" | jq -r '.provider')
  MODEL=$(echo "$entry" | jq -r '.model')
  EFFORT=$(echo "$entry" | jq -r '.effort')

  echo "[PHOENIX d=${PHOENIX_DEPTH}] Intentando $TIER -> $PROVIDER:$MODEL ($EFFORT)..." >&2

  # El juez no necesita herramientas de edición (agy no ofrece aquí esa restricción).
  # Sí puede ejecutar pruebas, tipos y build en la copia desechable (sin eso sólo lee y no da PASS).
  CLAUDE_RO=()
  [ "$TIER" = "REVIEWER" ] && CLAUDE_RO=(--disallowedTools=Edit,Write,NotebookEdit --allowedTools
    "Bash(npm test:*)" "Bash(npm run test:*)" "Bash(npm run typecheck:*)" "Bash(npm run build:*)"
    "Bash(npx vitest:*)" "Bash(npx tsc:*)" "Bash(pnpm test:*)" "Bash(pnpm typecheck:*)" "Bash(pnpm build:*)")
  CLAUDE_TURNS=20; [ "$TIER" = "REVIEWER" ] && CLAUDE_TURNS=160

  # Cada juez recibe la copia limpia: lo que dejó el candidato anterior no cuenta.
  if [ "$TIER" = "REVIEWER" ]; then
    [ "$(git rev-parse --show-toplevel)" = "$(cd "$COPY" && pwd -P)" ] || die "No estoy en la copia: no limpio nada."
    git checkout -q -f --detach "$HEAD_SHA" && git clean -qffdx -e node_modules -e .venv -e graphify-out || die "No pude limpiar la copia de revisión."
  fi

  BEFORE=""
  [ "$TIER" != "REVIEWER" ] && [ -n "$STATE" ] && BEFORE=$(snapshot)

  # stdout es la respuesta; stderr es bitácora y sólo se muestra si el candidato falla.
  # Codex siempre limitado a la carpeta de trabajo, mande lo que mande ~/.codex/config.toml.
  case "$PROVIDER" in
    codex)  OUT=$(codex exec --model "$MODEL" -c "model_reasoning_effort=\"$EFFORT\"" --sandbox=workspace-write "$PROMPT" 2>"$ERRLOG" </dev/null); STATUS=$? ;;
    gemini) OUT=$("$HOME/.claude/scripts/gemini-rescue.sh" "$MODEL" "$EFFORT" "$PROMPT" 2>"$ERRLOG" </dev/null); STATUS=$? ;;  # Gemini Rescue vía agy
    claude) OUT=$(claude -p "$PROMPT" --model "$MODEL" --effort "$EFFORT" ${CLAUDE_RO[@]+"${CLAUDE_RO[@]}"} --max-turns "$CLAUDE_TURNS" 2>"$ERRLOG" </dev/null); STATUS=$? ;;
    *)      continue ;;
  esac
  # Ledger local de salida por proveedor (nunca aborta el router).
  [ $STATUS -eq 0 ] && [ -n "$OUT" ] && { _L="${PHOENIX_LEDGER:-$HOME/.claude/cache/phoenix-ledger.tsv}"; mkdir -p "$(dirname "$_L")" 2>/dev/null && printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$PROVIDER" "$TIER" "$(printf '%s' "$OUT" | wc -c | tr -d ' ')" >> "$_L" 2>/dev/null || true; }

  # Quien escribió, queda anotado (aunque luego haya fallado).
  if [ -n "$BEFORE" ] && [ "$(snapshot)" != "$BEFORE" ]; then
    mkdir -p "$STATE" && echo "$PROVIDER" >> "$STATE/authors-$BRANCH" || die "$PROVIDER escribió y no pude anotarlo: revisa con PHOENIX_AUTHOR=$PROVIDER."
  fi

  if [ "$TIER" = "REVIEWER" ]; then
    if [ "$(git -C "$REPO_TOP" rev-parse HEAD)" != "$HEAD_SHA" ] || [ -n "$(dirty)" ]; then
      die "La carpeta real cambió durante la revisión ($PROVIDER). Veredicto anulado; revisa git status."
    fi
    # Sólo vale la ÚLTIMA línea no vacía (se toleran ** y espacios): un "PASS" citado antes no cuenta.
    VERDICT=$(echo "$OUT" | grep -vE '^[[:space:]]*$' | tail -1 | sed -E 's/[[:space:]]+$//; s/^\*\*(.*)\*\*$/\1/' | grep -E '^VERDICT: (PASS|FAIL)$')
    if [ $STATUS -eq 0 ] && [ -n "$VERDICT" ]; then
      echo "$OUT"
      echo "[PHOENIX] reviewer=$PROVIDER:$MODEL commit=$HEAD_SHA $VERDICT" >&2
      mkdir -p "$STATE" || die "No pude registrar el veredicto."
      if [ "$VERDICT" = "VERDICT: PASS" ]; then
        printf 'base=%s\nspec=%s\nreviewer=%s:%s\n' "$BASE_SHA" "$SPEC_HASH" "$PROVIDER" "$MODEL" > "$STATE/pass-$HEAD_SHA" && [ -f "$STATE/pass-$HEAD_SHA" ] || die "No pude registrar el PASS."
        [ -z "$PATCH_ID" ] || cp "$STATE/pass-$HEAD_SHA" "$STATE/patch-$PATCH_ID" || die "No pude registrar el PASS del parche."
        rm -f "$STATE/fail-$BRANCH" "$STATE/rounds-$BRANCH"
        exit 0
      fi
      rm -f "$STATE/pass-$HEAD_SHA" ${PATCH_ID:+"$STATE/patch-$PATCH_ID"} || die "No pude borrar el PASS anterior: bórralo a mano."
      { echo "$HEAD_SHA"; echo "$OUT"; } > "$STATE/fail-$BRANCH"
      echo $((ROUNDS + 1)) > "$STATE/rounds-$BRANCH"
      exit 3
    fi
    echo "[FAILOVER] $PROVIDER:$MODEL no devolvió veredicto (exit $STATUS). Saltando al siguiente candidato..." >&2
    echo "$OUT" | tail -15 >&2   # para ver por qué no hubo veredicto
    tail -3 "$ERRLOG" >&2
    mark_quota "$PROVIDER"
    continue
  fi

  # Éxito = salió bien y respondió. Los códigos de error sólo cuentan si eso es TODA la respuesta
  # (<=3 líneas): una respuesta de verdad puede hablar de 429, créditos o cosas deprecadas.
  if [ $STATUS -eq 0 ] && [ -n "$OUT" ] && ! { [ "$(echo "$OUT" | wc -l)" -le 3 ] &&
       echo "$OUT" | grep -qE "insufficient_quota|RESOURCE_EXHAUSTED|rate_limit_error|model_not_found"; }; then
    echo "$OUT"
    echo "[PHOENIX] author=$PROVIDER" >&2
    exit 0
  fi

  echo "[FAILOVER] $PROVIDER:$MODEL falló o sin cuota (exit $STATUS). Saltando al siguiente candidato..." >&2
  tail -3 "$ERRLOG" >&2
  mark_quota "$PROVIDER"
done <<< "$CANDIDATES"

echo "[FATAL] Todos los proveedores del tier $TIER fallaron." >&2
exit 1
