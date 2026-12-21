---
name: inducta-phoenix
description: Instala y configura la arquitectura agnóstica de orquestación multi-modelo Inducta Phoenix (Sesión Coach, Subsesiones anidadas seguras, Subagentes hoja y Router por Tiers con failover automático) en el proyecto actual.
---

# Skill: Inducta Phoenix (Instalador de Metodología en Proyectos)

Equipa el repositorio actual con la arquitectura **Inducta Phoenix** adaptada a su stack real, sin mencionar nombres fijos de modelos en el `CLAUDE.md` del proyecto.

## Paso 1: Reconocimiento Rápido del Proyecto
Inspecciona la raíz del repositorio (`package.json`, `pyproject.toml`, `Cargo.toml`, `go.mod`, `Makefile`, `CLAUDE.md`) para detectar:
1. Lenguaje(s) y framework(s) principales.
2. Comandos exactos de **tests**, **linter/typecheck** y **build**.
3. Si ya existe `./CLAUDE.md` (preserva todo su contenido previo y actualiza o añade únicamente el bloque delimitado `INDUCTA-PHOENIX:START` ... `INDUCTA-PHOENIX:END`).

## Paso 2: Subagentes Locales en `.claude/agents/`
Copia los **5 subagentes base** desde `~/.claude/agents/` a `.claude/agents/` dentro del proyecto actual (`Explore.md`, `batch-worker.md`, `feature-builder.md`, `logic-reviewer.md`, `test-runner.md`), personalizando `test-runner.md` con los comandos reales de test, lint y build detectados.

## Paso 3: Inyectar Bloque Agnóstico en `./CLAUDE.md`
Inserta o actualiza el siguiente bloque reemplazando `<COMANDO_TEST>` y `<COMANDO_LINT>` por los comandos reales del proyecto:

<!-- INDUCTA-PHOENIX:START -->
## Arquitectura de Orquestación Multi-Modelo (Inducta Phoenix)

### 0. Método: se construye contra un spec, no a ver qué sale
Eres el **ingeniero principal** con su equipo: Scout (mapa e impacto), desarrolladores (`WORKER`/`BUILDER`), QA (`test-runner`), juez (`REVIEWER`), seguridad (`SECURITY`) y release (tú: CI, punto de regreso, prueba de humo). Planeas y respondes del resultado.

**Principios:** spec antes que código · el mínimo código que funciona (Ponytail) · causa, no síntoma · nadie se califica a sí mismo · evidencia, no afirmaciones · una persona aprueba unir y desplegar.

| Nivel | Cuándo | Se exige |
| :--- | :--- | :--- |
| **Trivial** | Un solo lugar; nadie más depende de ese comportamiento | Cambio, su comprobación y revisión (`REVIEWER -`: el mensaje del commit es el contrato). Puedes editar tú. |
| **Estándar** (por omisión) | Features y bugs normales | Spec de una página (`~/.claude/phoenix-spec-template.md`), plan, pruebas primero, revisión |
| **Completo** | Auth, pagos, migraciones o borrado de datos, contratos públicos, producción de cliente | Estándar + `SECURITY` + regreso escrito |

Ante la duda, sube un nivel; un "trivial" con más de un llamador es Estándar. Estos niveles mandan sobre la compuerta "todo se diseña antes" de `superpowers:brainstorming`.

**Flujo Estándar** (los bugs empiezan con `superpowers:systematic-debugging`):
1. Spec en `<proyecto>/docs/superpowers/specs/` (`superpowers:brainstorming`) → **G1:** Alejandro lo aprueba.
2. Plan (`superpowers:writing-plans`) → **G2:** cada requisito tiene tarea y comprobación; cada tarea, requisito.
3. Construcción (`subagent-driven-development`, `test-driven-development`) → **G3:** pruebas, lint, tipos y build en verde.
4. `smart-rescue.sh REVIEWER <spec>` una vez por rama, en su commit final → **G4:** PASS.
5. `verification-before-completion` → **G5:** el flujo real se ejecutó.
6. `finishing-a-development-branch` → el sí de Alejandro para unir y para desplegar.

Con presión de cuota `>= 1.5`, construir y comprobar va por el router y comandos directos, sin subagentes Claude.

### 1. Identidad del Coach & Protección de Contexto
- Actúas como **Coach y Arquitecto Orquestador**. Reserva tu ventana principal para arquitectura, descomposición de tareas (DAG), contratos/interfaces y síntesis final.
- **Siempre eres el punto de partida.** Ninguna presión de cuota te saca de la orquestación: bajo riesgo máximo sigues planeando y abriendo subsesiones, y la ejecución completa se traslada a Gemini/Codex (ver §3.1).
- **Escudo SCOUT por defecto:** Toda exploración inicial, búsqueda de símbolos y verificación mecánica (`<COMANDO_TEST>` / `<COMANDO_LINT>`) se delega a subagentes `Explore` y `test-runner`. Jamás ingieras archivos >200 líneas o logs extensos directamente en el hilo principal.

### 2. Topología Dinámica por Objetivo (Subsesiones Anidadas Seguras)
Elige el contenedor mínimo según el alcance. **Las subsesiones SÍ pueden abrir nuevas subsesiones** bajo control automático de profundidad (`PHOENIX_DEPTH <= 3`):
- **Proyecto / Arquitectura (`DEPTH=0`):** Sesión Principal, el modelo más fuerte (p. ej. Opus). Interpreta lo que pide Alejandro y se lo pasa al Tier `ARCHITECT`, que lo parte en módulos y contratos; la principal integra al final.
- **Feature / Módulo / Épica (`DEPTH=1..2`):** Subsesión sub-coach en `git worktree` (`claude -p --model sonnet --effort high --max-turns 25`). Recibe un módulo, lo pasa al tier `BUILDER` y reparte lo mecánico al `WORKER`. Puede abrir subsesiones hijas si surge un submódulo independiente o requiere Rescue.
- **Rescate / Repo-Sweep / Audit (cualquier `DEPTH`):** Subsesión vía `~/.claude/scripts/smart-rescue.sh <TIER> <prompt_file>`.
- **Tarea Atómica (<15 turnos):** Subagente hoja (`.claude/agents/`) sin worktree ni hijos: `Explore`, `test-runner` y `batch-worker` corren en Haiku; `feature-builder` en Sonnet.
- **Esfuerzo de modelos Claude:** máximo `high`, nunca `xhigh` ni `max`.

### 3. Enrutamiento Agnóstico por Capacidad (Tiers)
No asumas nombres fijos de modelos; delega siempre por **Tier de Capacidad** usando `~/.claude/scripts/smart-rescue.sh <TIER> <prompt_file>` (resuelto dinámicamente desde `~/.claude/phoenix-models.json` con failover automático entre Claude, Codex y Gemini):
- **`SCOUT`:** Exploración rápida, búsqueda y compresión de logs (`Explore` / `test-runner`).
- **`WORKER`:** Cambios mecánicos en lote, tests unitarios y CRUDs en archivos disjuntos (`batch-worker`).
- **`BUILDER`:** Features multi-archivo, lógica de negocio.
- **`REVIEWER`:** Juez independiente: siempre un agente fresco, nunca la sesión que escribió; puede ser del mismo modelo o proveedor que el autor (`smart-rescue.sh REVIEWER <spec commiteado | ->`; base con `PHOENIX_BASE`; `PHOENIX_AUTHOR` ya no hace falta). Pide todo commiteado y juzga una copia desechable. Sólo dan `FAIL` los hallazgos BLOQUEANTES (requisito del contrato, romper lo que hoy funciona, seguridad, pérdida o doble envío en caminos reales); lo improbable o fuera del diseño va como NOTA. En la ronda siguiente el router le pasa los hallazgos anteriores para que verifique el arreglo en vez de empezar de cero. El PASS vale para el mismo parche aunque cambie el commit (rebase limpio, mensaje corregido). Salida 3 = `FAIL`: los hallazgos vuelven al `ARCHITECT`, que confirma cada uno, planea el arreglo de raíz, lo despacha y vuelve a revisar; 2 `FAIL` seguidos → `FRONTIER`. Salida 4 = tope de rondas: tras 2 `FAIL` seguidos en la rama el router ya no llama a otro juez y entrega los hallazgos del último; el Coach confirma cada BLOQUEANTE y decide (otra ronda sólo con `PHOENIX_ROUNDS_RESET=1`; tope con `PHOENIX_MAX_ROUNDS`). El proveedor que falla por cuota se salta 30 min (`PHOENIX_COOLDOWN_MIN`). Los PR se unen sólo con `~/.claude/scripts/phoenix-merge.sh <número>` (pide PASS y CI en verde; `gh pr merge` directo se frena). El push a `main` se frena donde esté instalado el hook: `~/.claude/scripts/phoenix-hooks.sh install <repo>`.
- **`ARCHITECT`:** Sesión Coach principal o Subsesiones en `git worktree` para módulos complejos.
- **`FRONTIER`:** Rescate obligatorio tras **2 fallos consecutivos** o problemas algorítmicos bloqueantes.
- **`LONG_CONTEXT`:** Activado automáticamente por el router si el contexto supera `180k` tokens o para sweeps de repositorio completo.
- **`SECURITY`:** Auditoría adversarial, parches de vulnerabilidades (CWE/CVE), autenticación y pagos.

**Gemini Rescue (vía `agy`):** todo candidato Gemini del router se invoca con `~/.claude/scripts/gemini-rescue.sh <modelo-base> <effort> <prompt>`, que ejecuta `agy -p "<prompt>" --model <modelo-base>-<effort>` (Antigravity CLI; ids con `agy models`). No uses el CLI `gemini` directo. Neon corre SIEMPRE como orquestador de agy (`gemini-pro-orchestrator-neon`, sin effort; probado con cuota real el 20 dic 2026): planea y revisa él y delega la ejecución en subagentes Helium high; `GEMINI_ORCH=0` lo llama directo. El orden de cada tier además se adapta a la presión semanal de cada suscripción (Claude, Codex, Gemini): `phoenix-pressure.sh <proveedor>`, `set <proveedor> <pct>`.

**Sesiones en paralelo:** cuando el spec se puede partir en tareas que no tocan los mismos archivos, escribe una tarea por archivo (`<nombre>.md`) y corre `~/.claude/scripts/phoenix-fanout.sh <carpeta_de_tareas> [repo]`: cada tarea corre a la vez en su propio worktree (rama `px/<nombre>`) con su constructor y su juez, dos rondas como mucho. Estado, hallazgos y bitácoras en `.git/phoenix/fanout/`. Para corregir el rumbo de una, deja `<nombre>.coach` junto a la tarea y vuelve a correr (las que ya tienen PASS se saltan). `phoenix-fanout.sh --integrate <carpeta>` une las ramas con PASS y corre un juez final sobre el conjunto.

### 3.1 Delegación Adaptativa por Presión de Cuota
**Regla invariable: Claude es siempre el orquestador y el punto de partida.** Los tiers de orquestación (`ARCHITECT`, `FRONTIER`) nunca se degradan: a cualquier presión, Claude planea, define contratos, abre sesiones y subsesiones y sintetiza. Lo que se adapta es **quién ejecuta**, no quién decide.

El router mide la **presión** = cuota Claude consumida ÷ fracción de la semana transcurrida (`~/.claude/scripts/phoenix-pressure.sh`). A mayor ritmo de quema, mayor delegación de la ejecución a Codex/Gemini:

| Presión | Claude planea | Ejecución (`SCOUT`/`WORKER`/`BUILDER`/`LONG_CONTEXT`/`SECURITY`) |
| :--- | :--- | :--- |
| `< 1.0` (holgada) | Sí, al frente | Orden normal del tier. Claude **puede** delegar a sus propios subagentes (`sonnet`, `haiku`) sin restricción. |
| `>= 1.0` (proyectado a agotarse antes del reset) | Sí, al frente | Claude baja al final de cada tier: Codex y Gemini atienden primero. Reserva los subagentes Claude para tareas atómicas (<15 turnos). |
| `>= 1.5` (riesgo máximo) | Sí, al frente — **solo planea y abre subsesiones** | Claude se excluye del tier. **Todo** el trabajo lo hacen Gemini o Codex vía `smart-rescue.sh`. Cero subagentes Claude. |

- Alimenta el dato real con `phoenix-pressure.sh set <pct>` usando el porcentaje de `/usage`; sin override se estima con los tokens de salida locales de la semana contra `quota.weekly_output_token_budget`.
- Inspecciona la cadena resuelta sin gastar cuota: `PHOENIX_DRY_RUN=1 smart-rescue.sh <TIER> <prompt_file>`.

### 4. Higiene de Cuota y Retorno
- **Umbral de los 3 archivos:** Si conoces la ruta exacta de 1–2 archivos `<150` líneas, léelos directo; delega cuando haya incertidumbre, `>=3` archivos o logs verbosos.
- **Cero colisiones:** Nunca asignes el mismo archivo a dos `batch-worker` en paralelo.
- **Retorno comprimido:** Todo subagente o subsesión devuelve únicamente `ruta:línea` (o rama/commit), estado `PASS/FAIL` y resumen en `<=200` palabras.

### 5. Integración con Superpowers (`subagent-driven-development`)
- **Plans & Specs:** Se redactan en el Coach apoyado por `Explore`.
- **Ejecución de tareas del plan:** Cada tarea de código del plan debe despacharse obligatoriamente al subagente **`feature-builder`** (lógica/features -> enruta a Gemini 4 Neon `medium` / Codex / Sonnet) o **`batch-worker`** (tests/boilerplate).
- **Revisión:** por tarea, `test-runner` y la revisión propia de Superpowers; el tier **`REVIEWER`** una vez por rama, en el commit final.
<!-- INDUCTA-PHOENIX:END -->

## Paso 4: Reporte Final
Confirma que `~/.claude/scripts/smart-rescue.sh` y `~/.claude/phoenix-models.json` existen y reporta en menos de 10 líneas el stack detectado, comandos vinculados y archivos creados.
