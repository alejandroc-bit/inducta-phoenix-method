---
name: inducta-phoenix-actualize
description: Audita los modelos más recientes de Anthropic (Claude), OpenAI (ChatGPT/Codex) y Google (Gemini), compara sus capacidades y benchmarks vigentes, y actualiza automáticamente ~/.claude/phoenix-models.json y los aliases de los subagentes manteniendo la resiliencia del harness Inducta Phoenix.
---

# Skill: Inducta Phoenix Actualize (Auto-Actualizador de Capacidades)

Tu objetivo es mantener el registro central `~/.claude/phoenix-models.json` actualizado con los mejores modelos disponibles en cada proveedor sin romper la compatibilidad del harness.

## Paso 1: Inspección del Estado Actual
1. Lee `~/.claude/phoenix-models.json` y anota la fecha `last_updated` y los modelos configurados por tier.
2. Verifica qué CLIs están instalados y disponibles en el entorno (`claude --version`, `codex --version`, `agy --version`; Gemini va por `agy`, no por el CLI `gemini`) y qué modelos soportan si ofrecen comando de listado (`agy models`).

## Paso 2: Investigación de Capacidades y Benchmarks Vigentes
Usa búsqueda web (o herramientas de consulta disponibles) para verificar los lanzamientos más recientes y benchmarks actuales de **Anthropic (Claude)**, **OpenAI (ChatGPT / Codex)** y **Google (Gemini)** en las siguientes dimensiones:
1. **Costo/Latencia extrema (`SCOUT` / `WORKER`):** Mejor modelo ultra-barato para `Grep`/`Glob`, logs y ediciones mecánicas.
2. **Ingeniería diaria y Terminal (`BUILDER`):** Mejor relación precio/rendimiento en coding agéntico y Code Review (Terminal-Bench / SWE-bench).
3. **Arquitectura y Razonamiento Profundo (`ARCHITECT` / `FRONTIER`):** Líderes en SWE profundo, razonamiento formal y resolución de bugs complejos.
4. **Contexto Largo y Repo-Sweeps (`LONG_CONTEXT`):** Líder en recuperación en ventanas de 500k–1M+ tokens y refactorizaciones transversales.
5. **Seguridad y Parcheo (`SECURITY`):** Líder en detección/parcheo de vulnerabilidades (CWE/CVE/SEC-bench).
6. **Juez independiente (`REVIEWER`):** Mejor revisor de código de cada proveedor; el router descarta al proveedor que escribió el cambio.
7. **Deprecaciones:** Detecta si algún modelo actualmente listado en `phoenix-models.json` fue deprecado o reemplazado.

## Paso 2b: Datos duros — Artificial Analysis Coding Agent Index (obligatorio)
Fuente cuantitativa: https://artificialanalysis.ai/agents/coding-agents (índice agéntico = Terminal-Bench v4 + FrontierCode 2.0 + SWE-Atlas QnA, con costo real USD por tarea). Se consume con la API local (creada con reverse-api-engineer; instalada con `uv tool install reverse-api-engineer`, binario de respaldo si el HTML cambia: `reverse-api-engineer agent`):
```bash
~/.claude/scripts/aa-coding-index.py fetch      # refresca caché ~/.claude/cache/aa-coding-index.json
~/.claude/scripts/aa-coding-index.py frontier   # Pareto índice-vs-$ por proveedor (claude/codex/gemini) + "+1pt = $X"
~/.claude/scripts/aa-coding-index.py table --json
```
Cada proveedor se mide solo en su arnés nativo (Claude Code, Codex, Antigravity CLI=agy) y con su propio modelo. Reglas para proponer el arreglo:
1. **Claude siempre es el main** (aquí se programa; ARCHITECT/FRONTIER-orquestación y la ventana principal). Lo que se optimiza es a quién se delega el resto.
2. **Por tier, elige el punto de la frontera Pareto más barato que cumpla la banda de índice:** SCOUT/WORKER ≥ ~0.35–0.45; BUILDER ≥ ~0.50; REVIEWER/ARCHITECT/SECURITY ≥ ~0.55; FRONTIER = el índice más alto disponible sin importar costo.
3. **¿Más potente o no? Mira `+1pt = $X`:** sube de modelo/effort solo si el salto marginal es ≤ ~$0.5–1 por punto de índice (BUILDER/WORKER) o ≤ ~$2 (REVIEWER/ARCHITECT); en FRONTIER se acepta cualquier salto. Un salto de decenas de $/punto (p. ej. Xhigh→Max) es un no.
4. Descarta entradas `unavailable`, sin costo, y los arneses "A + B critic" / Fusion (no son invocables por el router).
5. Mapea el nombre del índice al ID real del CLI (`agy models`, `codex` models, aliases `haiku/sonnet/opus`) antes de escribirlo; si un modelo del índice no existe en el CLI, usa el siguiente de la frontera y repórtalo.
6. Mantén ≥3 proveedores por tier ordenados por mérito; el índice decide el orden, la cuota Claude (`phoenix-pressure.sh`) decide cuándo Claude cede.

## Paso 3: Respaldo y Actualización Segura
1. Crea un respaldo fechado antes de editar:
   `cp ~/.claude/phoenix-models.json ~/.claude/phoenix-models.json.bak.$(date +%Y%m%d)`
2. Actualiza `~/.claude/phoenix-models.json` conservando siempre:
   - La estructura exacta de los 8 tiers (`SCOUT`, `WORKER`, `BUILDER`, `REVIEWER`, `ARCHITECT`, `FRONTIER`, `LONG_CONTEXT`, `SECURITY`).
   - El bloque `quota` íntegro (presión adaptativa de cuota Claude); nunca lo elimines ni cambies sus llaves.
   - Al menos **3 proveedores distintos** por tier (Claude, Codex, Gemini) ordenados por mérito real para garantizar failover cruzado.
   - Aliases genéricos de Claude (`haiku`, `sonnet`, `opus`) donde aplique, y nombres exactos de modelo para modelos especializados, Codex y Gemini.
   - Campos `version` (formato `YYYY.MM`) y `last_updated` (fecha ISO actual).
3. Valida la sintaxis del JSON con `jq . ~/.claude/phoenix-models.json > /dev/null`. Si falla, restaura el respaldo de inmediato.

## Paso 4: Reporte de Cambios
Incluye la frontera del índice usada (fecha de `fetch`, índice, $/tarea, `+1pt`) como justificación de cada tier. Presenta una tabla concisa comparando **Antes vs. Después** únicamente para los tiers que cambiaron, justificando cada cambio con el benchmark o ventaja de costo/capacidad que lo motivó, y confirma que el respaldo quedó guardado.
