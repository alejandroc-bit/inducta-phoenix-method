#!/usr/bin/env bash
# Inducta Phoenix — Model-Agnostic Router & Failover
# Uso:  smart-rescue.sh <SCOUT|WORKER|BUILDER|ARCHITECT|FRONTIER|LONG_CONTEXT|SECURITY> <prompt_file> [work_dir]
#       smart-rescue.sh REVIEWER <spec commiteado | -> [work_dir]     ('-' = trivial: los mensajes de commit)
# REVIEWER: juzga HEAD contra PHOENIX_BASE (def. origin/HEAD, origin/main o main) en una copia desechable.
#           Autor = lo que el router vio escribir en la rama + PHOENIX_AUTHOR. Salida: 0=PASS, 3=FAIL, 4=tope de rondas (PHOENIX_MAX_ROUNDS, def. 2).
#           Con docs/juez.md en HEAD el juez es acotado: el router corre las pruebas, Trivial no lleva juez,
#           1 ronda (2 con "Riesgo: sí") y sólo bloquea un BLOQUEANTE con uso, reproducción y pérdida.
# Medición: una línea TSV por llamada en PHOENIX_MEDICION (def. cache/phoenix-medicion.tsv).
# Pruebas: ~/.claude/scripts/phoenix-test.sh y phoenix-acotado-test.sh

set -uo pipefail
# Variables de git heredadas apuntarían el checkout y la limpieza del juez a la carpeta real.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_NAMESPACE
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd -P)
PHOENIX_ROOT=$(cd "$SCRIPT_DIR/.." && pwd -P)

TIER="${1:-FRONTIER}"
PROMPT_FILE="${2:-}"
WORK_DIR="${3:-$(pwd)}"
REGISTRY="${PHOENIX_ROOT}/phoenix-models.json"
die() { echo "[ERROR] $*" >&2; exit 1; }

# Proveedor que acaba de quedarse sin cuota: se salta un rato en vez de perder el intento cada vez.
COOL_DIR="${PHOENIX_COOLDOWN_DIR:-${PHOENIX_ROOT}/cache}"
COOL_MIN=${PHOENIX_COOLDOWN_MIN:-30}
cooling() { [ -n "$(find "$COOL_DIR/phoenix-cooldown-$1" -mmin "-$COOL_MIN" 2>/dev/null)" ]; }
mark_quota() {  # $1 = proveedor; lee $OUT y $ERRLOG del intento que falló
  # ponytail: firma por texto. Una respuesta larga que hable de cuotas no cuenta (sólo <=3 líneas o stderr).
  { [ "$(echo "$OUT" | wc -l)" -le 3 ] && echo "$OUT"; tail -5 "$ERRLOG" 2>/dev/null; } |
    grep -qiE 'insufficient_quota|RESOURCE_EXHAUSTED|rate_limit_error|quota reached|usage limit' || return 0
  mkdir -p "$COOL_DIR" && touch "$COOL_DIR/phoenix-cooldown-$1"
  echo "[CUOTA] $1 sin cuota: se salta durante ${COOL_MIN} min." >&2
}

# Medición: fecha, repo, rama, tier, proveedor, modelo, segundos, ronda, resultado, tokens. Nunca aborta el router.
medir() {  # $1=tier $2=proveedor $3=modelo $4=segundos $5=ronda $6=resultado $7=tokens
  local f="${PHOENIX_MEDICION:-${PHOENIX_ROOT}/cache/phoenix-medicion.tsv}"
  { mkdir -p "$(dirname "$f")" && printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$MED_REPO" "$MED_BRANCH" "$@" >> "$f"; } 2>/dev/null || true
}

# Un comando por línea del primer bloque ``` bajo "## Comandos de prueba".
comandos_prueba() {
  printf '%s\n' "$1" | tr -d '\r' | awk '
    f && /^[[:space:]]*```/ { exit }
    f { if ($0 !~ /^[[:space:]]*(#|$)/) print; next }
    /^## / { s = ($0 ~ /^## Comandos de prueba[[:space:]]*$/); next }
    s && /^[[:space:]]*```/ { f = 1 }'
}

# ¿Hay al menos un BLOQUEANTE con Uso, Reproducir y Se pierde? Tolera markdown: un fallo real no se pierde por formato.
bloqueante_completo() {
  printf '%s\n' "$1" | awk '
    function vacio(v) { v = tolower(v); gsub(/[[:space:].]/, "", v); return v == "" || v == "-" || v == "ninguno" || v == "ninguna" || v == "n/a" }
    function cierra() { if (dentro && d["u"] && d["r"] && d["p"]) ok = 1 }
    {
      gsub(/\r|\*\*|__|`/, "")
      gsub(/([Uu][Ss][Oo]( [Rr][Ee][Aa][Ll])?|[Rr][Ee][Pp][Rr][Oo][Dd][Uu][Cc][Ii][Rr]|[Ss][Ee] [Pp][Ii][Ee][Rr][Dd][Ee])[[:space:]]*:/, "\n&")
      n = split($0, parte, "\n")
      for (i = 1; i <= n; i++) {
        t = parte[i]
        sub(/^[[:space:]#>|*+-]*/, "", t); sub(/^[0-9]+[.)][[:space:]]*/, "", t)
        low = tolower(t); k = ""
        if (low ~ /^\[?bloqueantes?([^a-z]|$)/) { cierra(); dentro = 1; split("", d); falta = ""; continue }
        if (low ~ /^(nota|notas|verdict)([^a-z]|$)/) { cierra(); dentro = 0; continue }
        if (low ~ /^uso( [^:]*)?:/) k = "u"
        else if (low ~ /^((c(o|ó)mo )?reproducir|reproducci(o|ó)n)[^:]*:/) k = "r"
        else if (low ~ /^((qu(e|é) )?se pierde)[^:]*:/) k = "p"
        if (k != "") { sub(/^[^:]*:/, "", t); if (vacio(t)) falta = k; else { d[k] = 1; falta = "" } }
        else if (falta != "" && !vacio(t)) { d[falta] = 1; falta = "" }
      }
    }
    END { cierra(); exit !ok }'
}

# ¿El arreglo agrega o cambia un archivo de prueba? docs/ y texto no cuentan.
prueba_tocada() {  # $1 = commit que reprobó
  git -C "$REPO_TOP" -c core.quotepath=off diff --name-status -M "$1" "$HEAD_SHA" |
    awk -F'\t' '$1 == "A" || $1 == "M" || ($1 ~ /^R/ && $1 != "R100") { print $NF }' |
    grep -vE '^docs/|\.(md|txt)$' |
    grep -E '(^|/)(tests?|__tests__|spec)/|(^|/|[-_.])([Tt]ests?|spec)[-_.][^/]*$|[a-z0-9]Tests?\.(swift|java|kt|cs)$' >/dev/null
}

registrar_pass() {  # $1 = quién dio el PASS
  mkdir -p "$STATE" || die "No pude registrar el veredicto."
  printf 'base=%s\nspec=%s\nreviewer=%s\n' "$BASE_SHA" "$SPEC_HASH" "$1" > "$STATE/pass-$HEAD_SHA" && [ -f "$STATE/pass-$HEAD_SHA" ] || die "No pude registrar el PASS."
  [ -z "$PATCH_ID" ] || cp "$STATE/pass-$HEAD_SHA" "$STATE/patch-$PATCH_ID" || die "No pude registrar el PASS del parche."
  rm -f "$STATE/fail-$BRANCH" "$STATE/rounds-$BRANCH" ${SEEN:+"$SEEN"}
}
borrar_pass() {
  rm -f "$STATE/pass-$HEAD_SHA" ${PATCH_ID:+"$STATE/patch-$PATCH_ID"} || die "No pude borrar el PASS anterior: bórralo a mano."
}
carpeta_intacta() {
  [ "$(git -C "$REPO_TOP" rev-parse HEAD)" = "$HEAD_SHA" ] && [ -z "$(dirty)" ]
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

STATE=""; BRANCH=""; ACOTADO=0; SEEN=""; ROUND=0
MED_REPO=$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")
MED_BRANCH=$(git symbolic-ref --short -q HEAD 2>/dev/null || echo detached)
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
  RULES_FILE=phoenix-reviewer.md
  if git cat-file -e HEAD:docs/juez.md 2>/dev/null; then
    ACOTADO=1; RULES_FILE=phoenix-reviewer-acotado.md
    JUEZ=$(git show HEAD:docs/juez.md) || die "No pude leer docs/juez.md en HEAD."
    NIVEL_TRIVIAL=0; RIESGO=0
    if [ -z "$SPEC_ABS" ]; then
      NIVEL_TRIVIAL=1
    else
      # Trivial sólo si TODAS las líneas de nivel lo son: un contrato conjunto trae varias.
      NIVELES=$(grep -E '^[[:space:]#>*_-]*Nivel[*_]*:' <<<"$CONTRACT" || true)
      [ -n "$NIVELES" ] && ! grep -qvE 'Nivel[*_]*:[*_[:space:]]*Trivial[^|]*$' <<<"$NIVELES" && NIVEL_TRIVIAL=1
      # Sin tubería: con pipefail, grep -q cortaría a printf en un spec grande y el riesgo se perdería.
      <<<"$CONTRACT" grep -qE '(^|[.|])[[:space:]#>*_-]*Riesgo[*_]*:[*_[:space:]]*(s|S)(i|I|í|Í)([^[:alpha:]]|$)' && RIESGO=1
      SEEN="$STATE/acotado-$BRANCH--$(printf '%s' "$SPEC_REL" | git hash-object --stdin)"
    fi
  fi
  RULES=$(cat "${PHOENIX_ROOT}/$RULES_FILE") && [ -n "$RULES" ] || die "Falta $RULES_FILE."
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
    PRINCIPLES=$(cat "${PHOENIX_ROOT}/phoenix-principles.md") || die "Falta phoenix-principles.md."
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
PRESSURE_BIN="${SCRIPT_DIR}/phoenix-pressure.sh"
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
#    Puede compartir modelo o proveedor con el autor; manda el orden del tier.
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
  SIN_JUEZ=""; PRIOR_SHA=""; ROUNDS=0
  if [ "$ACOTADO" = "0" ]; then
    # Tope de rondas: tras N FAIL seguidos el juez ya no corre; decide el Coach (FRONTIER) o el usuario.
    MAX_ROUNDS=${PHOENIX_MAX_ROUNDS:-2}
    [ "${PHOENIX_ROUNDS_RESET:-0}" = "1" ] && rm -f "$STATE/rounds-$BRANCH"
    ROUNDS=$(cat "$STATE/rounds-$BRANCH" 2>/dev/null || echo 0)
    if [ "$ROUNDS" -ge "$MAX_ROUNDS" ]; then
      echo "[TOPE] $ROUNDS FAIL seguidos en esta rama: no se llama a otro juez. Abajo, los hallazgos del último. Confirma cada BLOQUEANTE y decide; para otra ronda: PHOENIX_ROUNDS_RESET=1." >&2
      sed 1d "$STATE/fail-$BRANCH" 2>/dev/null
      exit 4
    fi
  else
    [ "${PHOENIX_ROUNDS_RESET:-0}" = "1" ] && [ -n "$SEEN" ] && rm -f "$SEEN"
    if [ -n "$SEEN" ] && [ -f "$SEEN" ]; then
      # Este spec ya reprobó en esta rama: línea 1 commit, 2 rondas, 3 riesgo, resto el veredicto.
      PRIOR_SHA=$(sed -n 1p "$SEEN"); ROUNDS=$(sed -n 2p "$SEEN")
      [ "$(sed -n 3p "$SEEN")" = "1" ] && RIESGO=1
      if [ "$RIESGO" = "1" ]; then
        if [ "$ROUNDS" -ge 2 ]; then
          echo "[TOPE] $ROUNDS FAIL con este spec: no se llama a otro juez. Decide una persona; abajo, el último veredicto. Para otra ronda: PHOENIX_ROUNDS_RESET=1." >&2
          sed '1,3d' "$SEEN"
          exit 4
        fi
        [ "$PRIOR_SHA" != "$HEAD_SHA" ] || { echo "[ARREGLO] $HEAD_SHA ya reprobó: commitea el arreglo antes de la segunda ronda." >&2; sed '1,3d' "$SEEN"; exit 3; }
      else
        if ! git merge-base --is-ancestor "$PRIOR_SHA" "$HEAD_SHA" 2>/dev/null; then
          echo "[ARREGLO] HEAD no desciende de $PRIOR_SHA (el que reprobó): el arreglo va en un commit nuevo encima. Si no se puede, PHOENIX_ROUNDS_RESET=1." >&2
          exit 3
        fi
        if ! prueba_tocada "$PRIOR_SHA"; then
          echo "[ARREGLO] Sin segunda ronda: desde $PRIOR_SHA falta agregar o cambiar un archivo de prueba que reproduzca el fallo (docs/ no cuenta). Abajo, el veredicto." >&2
          sed '1,3d' "$SEEN"
          exit 3
        fi
        SIN_JUEZ="tests-after-fail"
      fi
    elif [ "$NIVEL_TRIVIAL" = "1" ] && [ "$RIESGO" = "0" ]; then
      # Un FAIL pendiente en la rama no se borra llamando Trivial al cambio.
      H='????????????????????????????????????????'
      [ "${PHOENIX_ROUNDS_RESET:-0}" = "1" ] && rm -f "$STATE/acotado-$BRANCH--"$H
      for f in "$STATE/acotado-$BRANCH--"$H; do
        [ -f "$f" ] || continue
        echo "[ARREGLO] Hay un FAIL pendiente en esta rama: revisa el arreglo con el spec que reprobó, no como Trivial." >&2
        sed '1,3d' "$f"
        exit 3
      done
      SIN_JUEZ="tests"
    fi
    # Un comando por línea del primer bloque ``` bajo "## Comandos de prueba".
    CMDS=$(comandos_prueba "$JUEZ")
    [ -n "$CMDS" ] || die "docs/juez.md no tiene comandos: bajo '## Comandos de prueba' va un bloque \`\`\` con uno por línea."
  fi
  ROUND=$((ROUNDS + 1))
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

# 7. Juez acotado: las pruebas las corre el router, todas a la vez, antes de cualquier juez.
if [ "$ACOTADO" = "1" ]; then
  T0=$(date +%s); N=0; RED=0; TEST_OUT=""
  while IFS= read -r cmd; do
    N=$((N + 1))
    ( bash -c "$cmd" </dev/null >"$COPY_ROOT/prueba-$N.log" 2>&1; echo $? >"$COPY_ROOT/prueba-$N.rc" ) &
  done <<< "$CMDS"
  wait
  N=0
  while IFS= read -r cmd; do
    N=$((N + 1))
    RC=$(cat "$COPY_ROOT/prueba-$N.rc" 2>/dev/null || echo 1)
    [ "$RC" = "0" ] || RED=1
    TEST_OUT="$TEST_OUT\$ $cmd   (exit $RC)
$(tail -n 80 "$COPY_ROOT/prueba-$N.log" | tail -c 6000 | LC_ALL=C tr -d '\000')
"
  done <<< "$CMDS"
  SECS=$(($(date +%s) - T0))
  carpeta_intacta || die "Las pruebas cambiaron la carpeta real. Revisa git status."
  if [ "$RED" = "1" ]; then
    medir "$TIER" - tests "$SECS" 0 tests_fail sin_dato
    borrar_pass
    printf '%s\n' "$TEST_OUT"
    echo "[PRUEBAS] En rojo: no se llama a ningún juez (no consume ronda)." >&2
    exit 3
  fi
  if [ -n "$SIN_JUEZ" ]; then
    medir "$TIER" - tests "$SECS" 0 tests_pass sin_dato
    registrar_pass "$SIN_JUEZ"
    printf '%s\n' "$TEST_OUT"
    echo "[PHOENIX] reviewer=$SIN_JUEZ commit=$HEAD_SHA VERDICT: PASS (sin juez)" >&2
    exit 0
  fi
  # El expediente: reglas, juez.md, spec, diff y salida de pruebas. Va en un solo argumento: hay que acotarlo.
  # El spec no se repite en el diff: ya va como contrato.
  git diff --no-ext-diff "$BASE_SHA" "$HEAD_SHA" -- ":(top)" ${SPEC_REL:+":(top,exclude,literal)$SPEC_REL"} | LC_ALL=C tr -d '\000' > "$COPY_ROOT/diff"
  # Linux admite 128 KB por argumento: el diff se queda con lo que dejen las demás partes.
  FIJO=$(printf '%s' "$RULES$JUEZ$CONTRACT" | wc -c)
  PRUEBAS=$(printf '%s' "$TEST_OUT" | tail -c 30000 | wc -c)
  PREVIO=0; [ -z "$PRIOR_SHA" ] || PREVIO=$(sed '1,3d' "$SEEN" | head -c 12000 | wc -c)
  DIFF_MAX=$((115000 - FIJO - PRUEBAS - PREVIO))
  [ "$DIFF_MAX" -le 60000 ] || DIFF_MAX=60000
  [ "$DIFF_MAX" -ge 4000 ] || die "El expediente no cabe: el spec y docs/juez.md son demasiado grandes (divide el spec)."
  if [ "$(wc -c < "$COPY_ROOT/diff")" -le "$DIFF_MAX" ]; then
    DIFF=$(cat "$COPY_ROOT/diff")
  else
    DIFF="$(head -c "$DIFF_MAX" "$COPY_ROOT/diff" | sed '$d')

[DIFF RECORTADO. Lo que falta: \`git diff $BASE_SHA $HEAD_SHA -- <archivo>\`. Todos los archivos tocados:]
$(git diff --stat=120 "$BASE_SHA" "$HEAD_SHA" | tail -c 3000)"
  fi
  PROMPT="$RULES

Base: $BASE_SHA
Commit a juzgar: $HEAD_SHA

## docs/juez.md
$JUEZ

## Contrato
$CONTRACT

## Diff
$DIFF

## Salida de las pruebas (las corrió el router; todas en verde)
$(printf '%s' "$TEST_OUT" | tail -c 30000)"
  if [ -n "$PRIOR_SHA" ]; then
    PROMPT="$PROMPT

## Ronda de verificación
Un juez anterior revisó $PRIOR_SHA y dio FAIL con lo de abajo. Confirma si cada BLOQUEANTE quedó arreglado (\`git diff $PRIOR_SHA $HEAD_SHA\`). No abras temas nuevos en archivos sin cambios desde ese commit, salvo con una prueba en rojo.

$(sed '1,3d' "$SEEN" | head -c 12000)"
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
  [ "$ACOTADO" = "1" ] && CLAUDE_TURNS=30

  # Cada juez recibe la copia limpia: lo que dejó el candidato anterior no cuenta.
  if [ "$TIER" = "REVIEWER" ]; then
    [ "$(git rev-parse --show-toplevel)" = "$(cd "$COPY" && pwd -P)" ] || die "No estoy en la copia: no limpio nada."
    git checkout -q -f --detach "$HEAD_SHA" && git clean -qffdx -e node_modules -e .venv -e graphify-out || die "No pude limpiar la copia de revisión."
  fi

  BEFORE=""
  [ "$TIER" != "REVIEWER" ] && [ -n "$STATE" ] && BEFORE=$(snapshot)

  T0=$(date +%s); TOKENS=sin_dato; : > "$ERRLOG"
  # stdout es la respuesta; stderr es bitácora y sólo se muestra si el candidato falla.
  # Codex siempre limitado a la carpeta de trabajo, mande lo que mande ~/.codex/config.toml.
  case "$PROVIDER" in
    codex)  OUT=$(codex exec --model "$MODEL" -c "model_reasoning_effort=\"$EFFORT\"" --sandbox=workspace-write "$PROMPT" 2>"$ERRLOG" </dev/null); STATUS=$? ;;
    gemini) OUT=$("${SCRIPT_DIR}/gemini-rescue.sh" "$MODEL" "$EFFORT" "$PROMPT" 2>"$ERRLOG" </dev/null); STATUS=$? ;;  # Gemini Rescue vía agy
    claude) OUT=$(claude -p "$PROMPT" --model "$MODEL" --effort "$EFFORT" ${CLAUDE_RO[@]+"${CLAUDE_RO[@]}"} --max-turns "$CLAUDE_TURNS" --output-format json 2>"$ERRLOG" </dev/null); STATUS=$? ;;
    *)      continue ;;
  esac
  SECS=$(($(date +%s) - T0))
  # Tokens: sólo los que el CLI reporta. Si claude contesta texto plano, se usa tal cual.
  if [ "$PROVIDER" = "claude" ] && printf '%s' "$OUT" | jq -es 'length == 1 and (.[0] | type == "object" and .type == "result")' >/dev/null 2>&1; then
    TOKENS=$(printf '%s' "$OUT" | jq -r '[.usage // {} | .input_tokens, .output_tokens, .cache_creation_input_tokens, .cache_read_input_tokens | numbers] | if length > 0 then add else "sin_dato" end')
    [ "$STATUS" -ne 0 ] || [ "$(printf '%s' "$OUT" | jq -r '.is_error // false')" != "true" ] || STATUS=1
    OUT=$(printf '%s' "$OUT" | jq -r '.result // .subtype // ""')
  elif [ "$PROVIDER" = "codex" ]; then
    TOKENS=$(awk 'tolower($0) ~ /tokens used/ { s = $0; sub(/.*[Uu]sed/, "", s); if (s !~ /[0-9]/) getline s; gsub(/[^0-9]/, "", s); t = s } END { print (t == "" ? "sin_dato" : t) }' "$ERRLOG")
  fi
  # Ledger local de salida por proveedor (nunca aborta el router).
  [ -n "$OUT" ] && { _L="${PHOENIX_LEDGER:-${PHOENIX_ROOT}/cache/phoenix-ledger.tsv}"; mkdir -p "$(dirname "$_L")" 2>/dev/null && printf '%s\t%s\t%s\t%s\n' "$(date +%s)" "$PROVIDER" "$TIER" "$(printf '%s' "$OUT" | wc -c | tr -d ' ')" >> "$_L" 2>/dev/null || true; }

  # Quien escribió, queda anotado (aunque luego haya fallado).
  if [ -n "$BEFORE" ] && [ "$(snapshot)" != "$BEFORE" ]; then
    mkdir -p "$STATE" && echo "$PROVIDER" >> "$STATE/authors-$BRANCH" || die "$PROVIDER escribió y no pude anotarlo: revisa con PHOENIX_AUTHOR=$PROVIDER."
  fi

  if [ "$TIER" = "REVIEWER" ]; then
    carpeta_intacta || die "La carpeta real cambió durante la revisión ($PROVIDER). Veredicto anulado; revisa git status."
    # Sólo vale la ÚLTIMA línea no vacía (se toleran ** y espacios): un "PASS" citado antes no cuenta.
    VERDICT=$(echo "$OUT" | grep -vE '^[[:space:]]*$' | tail -1 | sed -E 's/[[:space:]]+$//; s/^\*\*(.*)\*\*$/\1/' | grep -E '^VERDICT: (PASS|FAIL)$')
    if [ $STATUS -eq 0 ] && [ -n "$VERDICT" ]; then
      echo "$OUT"
      RESULT=$([ "$VERDICT" = "VERDICT: PASS" ] && echo pass || echo fail)
      if [ "$ACOTADO" = "1" ] && [ "$RESULT" = "fail" ] && ! bloqueante_completo "$OUT"; then
        echo "[AVISO] ¡FAIL SIN BLOQUEANTE COMPLETO (Uso, Reproducir, Se pierde): se toma como PASS! Lee los hallazgos de arriba." >&2
        RESULT=pass_sin_bloqueante; VERDICT="VERDICT: PASS"
      fi
      echo "[PHOENIX] reviewer=$PROVIDER:$MODEL commit=$HEAD_SHA $VERDICT" >&2
      medir "$TIER" "$PROVIDER" "$MODEL" "$SECS" "$ROUND" "$RESULT" "$TOKENS"
      if [ "$VERDICT" = "VERDICT: PASS" ]; then
        registrar_pass "$PROVIDER:$MODEL"
        exit 0
      fi
      mkdir -p "$STATE" || die "No pude registrar el veredicto."
      borrar_pass
      if [ "$ACOTADO" = "0" ]; then
        { echo "$HEAD_SHA"; echo "$OUT"; } > "$STATE/fail-$BRANCH"
        echo "$ROUND" > "$STATE/rounds-$BRANCH"
      elif [ -n "$SEEN" ]; then
        { echo "$HEAD_SHA"; echo "$ROUND"; echo "$RIESGO"; echo "$OUT"; } > "$SEEN" || die "No pude registrar el FAIL."
      fi
      exit 3
    fi
    medir "$TIER" "$PROVIDER" "$MODEL" "$SECS" "$ROUND" error "$TOKENS"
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
    medir "$TIER" "$PROVIDER" "$MODEL" "$SECS" 0 ok "$TOKENS"
    exit 0
  fi
  medir "$TIER" "$PROVIDER" "$MODEL" "$SECS" 0 error "$TOKENS"

  echo "[FAILOVER] $PROVIDER:$MODEL falló o sin cuota (exit $STATUS). Saltando al siguiente candidato..." >&2
  tail -3 "$ERRLOG" >&2
  mark_quota "$PROVIDER"
done <<< "$CANDIDATES"

echo "[FATAL] Todos los proveedores del tier $TIER fallaron." >&2
exit 1
