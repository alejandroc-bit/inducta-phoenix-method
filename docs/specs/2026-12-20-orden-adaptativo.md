# Spec: orden adaptativo por proveedor (Claude, Codex, Gemini) — Inducta Phoenix

Archivos a modificar (scripts de ~/.claude, espejados en este repo):
- scripts/phoenix-pressure.sh
- scripts/smart-rescue.sh (solo el paso 4 "Reordenamiento adaptativo" y registrar el ledger al final de cada intento)
- scripts/phoenix-test.sh (añadir casos nuevos; no quitar ninguno)
phoenix-models.json aporta `quota.rank_weight`=0.3 y `quota.providers.<p>.weekly_output_token_budget` (ver sección 6 para la matriz).

## Objetivo
Hoy sólo Claude tiene presión de cuota. Alejandro tiene 3 suscripciones (Claude, Codex, Gemini/agy) con cupo SEMANAL. Cada tier ya tiene 1º/2º/3º lugar. El orden debe adaptarse a la presión de CADA proveedor para aprovechar las 3 suscripciones de forma pareja: el que va más rápido de lo que su semana permite cede su lugar a los otros.

## 1) phoenix-pressure.sh — presión por proveedor
- `phoenix-pressure.sh [claude|codex|gemini]`: imprime la presión (stdout) del proveedor; detalle por stderr. Sin argumento = claude, salida idéntica a la actual (compatibilidad).
- presión = usado_frac / max(0.02, transcurrido_frac) (misma fórmula).
- Ventana: claude y gemini = desde el último `weekly_reset_dow` 00:00 local (lógica actual). codex = su ventana real: transcurrido_frac = 1 - (resets_at - ahora)/604800.
- Fuente de usado_frac, en este orden (la primera que exista):
  a) env `PHOENIX_PRESSURE_<CLAUDE|CODEX|GEMINI>` (valor ya de presión; lo devuelve directo). `PHOENIX_PRESSURE` sigue valiendo para claude.
  b) override en `~/.claude/phoenix-usage.json`, ahora por proveedor: `{"claude":{"pct_used":N,"as_of":ISO},"codex":{...},"gemini":{...}}`. El formato viejo plano `{"pct_used":N,...}` se lee como claude. `phoenix-pressure.sh set <pct>` (viejo, = claude) y `set <proveedor> <pct>`; `clear` borra todo y `clear <proveedor>` sólo ése. Mantén el mensaje en español.
  c) SOLO codex: el último evento `"rate_limits"` del rollout más reciente en `~/.codex/sessions/**/rollout-*.jsonl` (los .jsonl traen `"primary":{"used_percent":44.0,"window_minutes":10080,"resets_at":<epoch>}`). Úsalo sólo si window_minutes≈10080 y resets_at > ahora; si no, cae a (d). Lee sólo la cola del archivo (tail), no el archivo entero.
  d) proxy local: claude = método actual (output_tokens de transcripts). codex y gemini = ledger `~/.claude/cache/phoenix-ledger.tsv` (columnas: epoch, proveedor, tier, bytes_de_salida) sumando bytes/4 desde el inicio de la ventana, dividido por `.quota.providers.<p>.weekly_output_token_budget` (cae a `.quota.weekly_output_token_budget`).
- Caché: sólo claude con dato real (leer transcripts es caro; TTL 600 s, nombre actual). codex y gemini se calculan en cada llamada, porque su valor cambia con el reset, con el ledger y con los otros proveedores. `set`/`clear` borran las cachés. Las cachés escritas por una versión anterior expiran solas en 10 minutos: fuera de alcance.

## 2) smart-rescue.sh — paso 4
Reemplaza el bloque MODE/soft/hard/IS_ORCH/case por un orden por puntaje:
- P[p] = presión de cada proveedor presente en el tier (llama a phoenix-pressure.sh <p>; si falla, 0).
- Tiers de orquestación (`quota.orchestrator_tiers`): P[claude]=0 (Claude no se degrada ni se excluye ahí, igual que hoy).
- puntaje de la entrada i (0 = primer lugar) = i*W + P + (P>=soft ? 10 : 0), con W=`quota.rank_weight` (def. 0.3), soft=`quota.soft_pressure`.
- Se excluye todo proveedor con P >= `quota.hard_pressure`, salvo que no quede ninguno (entonces se quedan todos).
- Se ordena por puntaje ascendente; empate = orden del tier (estable).
- Una línea `[QUOTA]` por stderr con las presiones (`claude=0.63 codex=0.44 gemini=1.10`) y el orden final cuando difiere del orden del tier.
- `PHOENIX_DRY_RUN=1` imprime `TIER=... PRESSURE=claude:0.63,codex:0.44,gemini:1.10` seguido de la cadena, sin gastar cuota (los tests existentes que miran la cadena no deben romperse: revisa phoenix-test.sh y adapta SOLO las aserciones que dependan del formato de la línea TIER=, manteniendo su intención).
- `PHOENIX_PRESSURE` (valor único) sigue aplicando a claude.
- El enfriamiento por cuota (`cooling`/`mark_quota`) no cambia.

## 3) Ledger
Tras cada intento que devuelva salida (éxito o veredicto del juez), añade `epoch\tproveedor\ttier\tbytes(OUT)` a `~/.claude/cache/phoenix-ledger.tsv` (mkdir -p; si falla, no abortes el router). Una línea de bash.

## 4) Pruebas (en phoenix-test.sh, con PHOENIX_DRY_RUN=1 y env PHOENIX_PRESSURE_*, sin gastar cuota)
- Presiones todas iguales/bajas → orden = el del tier.
- gemini=1.8 (>= hard) en BUILDER → gemini no aparece (salvo que sea el único).
- Primer lugar con presión 0.9 y segundo con 0.1 (diferencia > W) → el segundo pasa al frente.
- Presión 1.2 (soft) → ese proveedor queda al final.
- Tier de orquestación (ARCHITECT) con PHOENIX_PRESSURE_CLAUDE=2.0 → claude NO se excluye.
- phoenix-pressure.sh sin argumento sigue imprimiendo un número; `set codex 50` y `clear codex` funcionan sobre un HOME temporal (no ensucies el phoenix-usage.json real: usa la variable HOME apuntando a un tmp o respalda y restaura).

## Reglas
- bash puro + jq/awk ya usados en el repo; macOS (BSD date/stat).
- Pasa `bash -n` en los 3 scripts y corre `bash ~/.claude/scripts/phoenix-test.sh` hasta que pase completo. Reporta su salida final (últimas 15 líneas).
- No cambies ningún otro comportamiento del router (juez, failover, enfriamiento, fanout). No toques ~/.claude/phoenix-usage.json real.
- Termina con un resumen de 10 líneas: qué cambiaste y el resultado de las pruebas.

## 5) Neon siempre orquestador (añadido por Alejandro, 20 dic 2026)
- `scripts/gemini-rescue.sh`: toda llamada a `gemini-4-neon` usa `gemini-pro-orchestrator-neon` (sin effort) con workers `gemini-helium-high`. `GEMINI_ORCH=0` la llama directo. Otros modelos no cambian.
- Verificado con una llamada real: el orquestador delegó en un subagente Helium y conservó `VERDICT: PASS` como última línea.

## 6) Matriz (phoenix-models.json)
- SCOUT: haiku, gpt-6-luna, gemini-4-hydrogen (medium). WORKER: gemini-helium high, gpt-6.2-sol medium, haiku medium.
- BUILDER: gemini-4-neon high, gpt-6.3-astra high, claude-fable-5-2 medium. REVIEWER: gpt-6.2-sol high, gemini-4-neon high, opus high.
- FRONTIER: gpt-6.3-astra high, gemini-4-neon xhigh, claude-fable-5-2 high. Claude nunca por encima de high.
- Skill: Opus principal -> ARCHITECT; Sonnet sub-coach de módulo (claude -p --model sonnet --effort high); Haiku explora.

## 7) Presión neutral sin dato de cuota (aprobado por Alejandro, 20 dic 2026)
- "Dato real" = env `PHOENIX_PRESSURE_<P>`, override, rollout vigente de Codex o proxy de transcripts de Claude. El ledger de Codex/Gemini no lo es.
- Sólo codex y gemini caen al ledger y usan max(ledger, promedio de los otros con dato real). `set`/`clear` borran las cachés. Claude sin tokens locales devuelve 0.00 (como antes) y no entra a ese promedio.
- `phoenix-fanout-test.sh` usa un ledger temporal. La tabla 3.1 del skill describe los tres proveedores.

## 8) Correcciones tras el juez y alcance (20 dic 2026)
- Alcance: README.md y docs/CLAUDE-global-block.md son parte del cambio; describen el comportamiento nuevo y quedarían falsos sin actualizarse.
- Claude sin transcripts no cuenta como dato real; Codex usa su último evento (ventana semanal en primary o secondary) y no usa caché; el lector respeta PHOENIX_LEDGER; el ledger registra todo intento con salida.
- Neon orquestador: la llamada real se verificó el 20 dic 2026 FUERA del sandbox del juez (agy necesita abrir un puerto local, que ese sandbox prohíbe). Salida: "Delegado al subagente letter-counter (Gemini Helium (High))" y última línea "VERDICT: PASS". No requiere re-verificación en sandbox.
