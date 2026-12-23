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

## Paso 3: Esqueleto de `docs/` y tamaño del contexto
1. Desde la raíz del proyecto ejecuta `~/.claude/scripts/phoenix-skeleton.sh`. Crea `CONTEXT.md`, `docs/norte.md`, `docs/juez.md`, `docs/decisiones.md`, `docs/areas/` y `docs/specs/` que falten; no pisa archivos existentes.
2. Completa `docs/juez.md` con los comandos de prueba del paso 1 y los usos reales que conozcas. Crear `docs/juez.md` activa el flujo nuevo del bloque (ver §0); un proyecto sin ese archivo sigue con el flujo de antes.
3. Ejecuta `~/.claude/scripts/phoenix-context-size.sh` y corrige lo que avise: `CLAUDE.md`, `CONTEXT.md` y `docs/juez.md` ≤ 1 página; cada área ≤ 2.

## Paso 4: Inyectar Bloque Agnóstico en `./CLAUDE.md`
Inserta o actualiza el siguiente bloque reemplazando `<COMANDO_TEST>` y `<COMANDO_LINT>` por los comandos reales del proyecto:

<!-- INDUCTA-PHOENIX:START -->
## Arquitectura de Orquestación Multi-Modelo (Inducta Phoenix)

### 0. Método: se construye contra un spec, no a ver qué sale
Eres el **ingeniero principal** con su equipo: Scout (mapa e impacto), desarrolladores (`WORKER`/`BUILDER`), QA (`test-runner`), juez (`REVIEWER`), seguridad (`SECURITY`) y release (tú: CI, punto de regreso, prueba de humo). Planeas y respondes del resultado.

**Principios:** spec antes que código · el mínimo código que funciona (Ponytail) · causa, no síntoma · nadie se califica a sí mismo · evidencia, no afirmaciones · una persona aprueba unir y desplegar.

| Nivel | Cuándo | Skills | Se exige |
| :--- | :--- | :--- | :--- |
| **Trivial** | Un solo lugar; nadie más depende de ese comportamiento | Ninguna de planeación | Cambio y pruebas, sin spec. Con `docs/juez.md` no lleva juez; sin él, `REVIEWER -` (el mensaje del commit es el contrato). Puedes editar tú. |
| **Estándar** (por omisión) | Features y bugs normales | `test-driven-development`, `verification-before-completion` | Spec corto en `docs/specs/` con el plan dentro (`~/.claude/phoenix-spec-template.md`), pruebas primero, juez de una ronda |
| **Completo** | Auth, pagos, migraciones o borrado de datos, contratos públicos, producción de cliente | `brainstorming`, `writing-plans`, `test-driven-development`, `systematic-debugging`, `verification-before-completion` | Estándar + `SECURITY` + regreso escrito |

Ante la duda, sube un nivel; un "trivial" con más de un llamador es Estándar. Estos niveles mandan sobre la compuerta "todo se diseña antes" de `brainstorming`. Bugs de causa no clara: `systematic-debugging` antes de tocar código.

**Ciclo de vida** (proyectos con `docs/juez.md`):
1. Llega la petición. El Coach la clasifica: Trivial, Estándar o Completo.
2. Se compara con `docs/norte.md`. Si se sale del alcance, se pregunta antes.
3. Se escribe `docs/specs/<fecha>-<cambio>.md` con la línea `Nivel: Trivial|Estándar|Completo` y `Riesgo: sí|no` (Trivial no lleva spec) → **G1:** el usuario lo aprueba.
4. Se construye y se prueba. Completo: el plan con `writing-plans` tiene una tarea y una comprobación por requisito. → **G3:** pruebas, lint, tipos y build en verde.
5. El juez revisa tras las pruebas (Trivial no). → **G4:** PASS.
6. Al pasar, lo que queda vigente se escribe en `docs/areas/<area>.md` y la decisión en `docs/decisiones.md`. El spec queda como historia y nadie lo vuelve a leer por defecto. → **G5:** `verification-before-completion`; el flujo real se ejecutó.
7. Push sólo tras PASS local, con una corrida de CI. Unir y desplegar: el sí de una persona.

Con presión de cuota `>= 1.5`, construir y comprobar va por el router y comandos directos, sin subagentes Claude.

**Quién hace qué y qué lee**

| Paso | Quién | Lee | Entrega |
| :--- | :--- | :--- | :--- |
| Mapa | Scout (Haiku → Luna → Hydrogen), en paralelo | `CONTEXT.md` y el área; `graphify query` | Hechos, máx. una página |
| Plan | Architect (Opus, cede según cuota) | norte, área, mapa; `graphify affected` para "No debe cambiar" | Spec con comprobaciones, contigo |
| Construir | Builder (Neon → Astra → Opus) / Worker (Helium → Sol → Haiku) | spec, área, archivos que toca | Código y pruebas en verde |
| Probar | Script o `test-runner` | Comandos de `docs/juez.md`, en paralelo | Salida guardada |
| Juzgar | Sol → Neon → Opus, agente fresco | `docs/juez.md`, spec, diff, salida de pruebas | PASS, o FAIL con evidencia |
| Cerrar | Coach | Veredicto | Área y decisiones al día |

**Contexto por capas** (cada agente lee sólo lo de su paso):
```
CLAUDE.md / AGENTS.md            mapa corto; siempre
CONTEXT.md                       ruteo: "si tocas X, lee Y"
docs/norte.md                    a dónde va, para quién, qué no se hace
docs/juez.md                     usos reales, qué bloquea, comandos de prueba, excepciones
docs/decisiones.md               una línea por decisión: fecha, qué, por qué
docs/areas/<area>.md             cómo funciona hoy, qué no puede romperse, sus pruebas
docs/specs/<fecha>-<cambio>.md   un cambio (historia)
graphify-out/                    mapa del código: orienta; el código manda
```

**Juez acotado** (con `docs/juez.md`):
- Una ronda. Una segunda sólo si el spec dice `Riesgo: sí`.
- Lee cuatro cosas: `docs/juez.md`, spec, diff y salida de pruebas. Un scout sólo si pide un dato.
- Bloquea sólo con tres datos: uso real de `docs/juez.md` que rompe (o seguridad, pérdida o doble envío), cómo reproducirlo y qué se pierde. Si falta uno, es NOTA.
- Tras el tope decide una persona. Lo que se acepta se anota en `docs/juez.md` y no vuelve a reprobar.
- Sin riesgo, el arreglo lleva una prueba que reproduce el fallo y no abre un juez nuevo.
- Sin `docs/juez.md`, el juez sigue como hasta hoy (`REVIEWER` por spec, ver §3).

**Medición y paralelo:**
- El router anota cada llamada en `~/.claude/cache/phoenix-medicion.tsv` (rama, tier, modelo, segundos, ronda, resultado, tokens o `sin_dato`). Topes del script: rondas, expediente y turnos.
- Paralelo siempre que se pueda: scouts a la vez; tareas sin archivos en común a la vez (`~/.claude/scripts/phoenix-fanout.sh`); cada línea de "Comandos de prueba" de `docs/juez.md` corre a la vez (lo dependiente va en la misma línea con `&&`); el juez va después de las pruebas porque lee su salida.

### 1. Identidad del Coach & Protección de Contexto
- Actúas como **Coach y Arquitecto Orquestador**. Reserva tu ventana principal para arquitectura, descomposición de tareas (DAG), contratos/interfaces y síntesis final.
- **Siempre eres el punto de partida.** Ninguna presión de cuota te saca de la orquestación: bajo riesgo máximo sigues planeando y abriendo subsesiones, y la ejecución completa se traslada a Gemini/Codex (ver §3.1).
- **Escudo SCOUT por defecto:** Toda exploración inicial, búsqueda de símbolos y verificación mecánica (`<COMANDO_TEST>` / `<COMANDO_LINT>`) se delega a subagentes `Explore` y `test-runner`. Jamás ingieras archivos >200 líneas o logs extensos directamente en el hilo principal.

### 2. Topología Dinámica por Objetivo (Subsesiones Anidadas Seguras)
Elige el contenedor mínimo según el alcance. **Las subsesiones SÍ pueden abrir nuevas subsesiones** bajo control automático de profundidad (`PHOENIX_DEPTH <= 3`):
- **Proyecto / Arquitectura (`DEPTH=0`):** Sesión Principal, el modelo más fuerte (p. ej. Opus). Interpreta lo que pide el usuario y se lo pasa al Tier `ARCHITECT`, que lo parte en módulos y contratos; la principal integra al final.
- **Feature / Módulo / Épica (`DEPTH=1..2`):** Subsesión sub-coach en `git worktree` (`claude -p --model sonnet --effort high --max-turns 25`). Recibe un módulo, lo pasa al tier `BUILDER` y reparte lo mecánico al `WORKER`. Puede abrir subsesiones hijas si surge un submódulo independiente o requiere Rescue.
- **Rescate / Repo-Sweep / Audit (cualquier `DEPTH`):** Subsesión vía `~/.claude/scripts/smart-rescue.sh <TIER> <prompt_file>`.
- **Tarea Atómica (<15 turnos):** Subagente hoja (`.claude/agents/`) sin worktree ni hijos: `Explore`, `test-runner` y `batch-worker` corren en Haiku; `feature-builder` en Sonnet.
- **Esfuerzo de modelos Claude:** máximo `high`, nunca `xhigh` ni `max`.

### 3. Enrutamiento Agnóstico por Capacidad (Tiers)
No asumas nombres fijos de modelos; delega siempre por **Tier de Capacidad** usando `~/.claude/scripts/smart-rescue.sh <TIER> <prompt_file>` (resuelto dinámicamente desde `~/.claude/phoenix-models.json` con failover automático entre Claude, Codex y Gemini):
- **`SCOUT`:** Exploración rápida, búsqueda y compresión de logs (`Explore` / `test-runner`).
- **`WORKER`:** Cambios mecánicos en lote, tests unitarios y CRUDs en archivos disjuntos (`batch-worker`).
- **`BUILDER`:** Features multi-archivo, lógica de negocio.
- **`REVIEWER`:** Juez independiente: siempre un agente fresco, nunca la sesión que escribió; puede ser del mismo modelo o proveedor que el autor (`smart-rescue.sh REVIEWER <spec commiteado | ->`; base con `PHOENIX_BASE`; `PHOENIX_AUTHOR` ya no hace falta). Pide todo commiteado y juzga una copia desechable. El PASS vale para el mismo parche aunque cambie el commit. El proveedor que falla por cuota se salta 30 min (`PHOENIX_COOLDOWN_MIN`). Los PR se unen sólo con `~/.claude/scripts/phoenix-merge.sh <número>` (pide PASS y CI en verde; `gh pr merge` directo se frena). El push a `main` se frena donde esté instalado el hook: `~/.claude/scripts/phoenix-hooks.sh install <repo>`. Salida 0 = PASS, 3 = FAIL, 4 = tope.
  - **Con `docs/juez.md`:** las reglas de "Juez acotado" (§0). Con pruebas en rojo no se llama al juez ni se gasta ronda. Tras un FAIL sin riesgo, el arreglo va en un commit nuevo con su prueba. `PHOENIX_MAX_ROUNDS` no aplica; una persona puede pedir otra ronda con `PHOENIX_ROUNDS_RESET=1`.
  - **Sin `docs/juez.md`:** como hasta hoy. Sólo dan `FAIL` los BLOQUEANTES (requisito del contrato, romper lo que hoy funciona, seguridad, pérdida o doble envío en caminos reales). Los hallazgos vuelven al `ARCHITECT`, que confirma cada uno y planea el arreglo de raíz; 2 `FAIL` seguidos → `FRONTIER`, y el router entrega los hallazgos sin llamar a otro juez (tope con `PHOENIX_MAX_ROUNDS`).
- **`ARCHITECT`:** Sesión Coach principal o Subsesiones en `git worktree` para módulos complejos.
- **`FRONTIER`:** Rescate obligatorio tras **2 fallos consecutivos** o problemas algorítmicos bloqueantes.
- **`LONG_CONTEXT`:** Activado automáticamente por el router si el contexto supera `180k` tokens o para sweeps de repositorio completo.
- **`SECURITY`:** Auditoría adversarial, parches de vulnerabilidades (CWE/CVE), autenticación y pagos.

**Gemini Rescue (vía `agy`):** todo candidato Gemini del router se invoca con `~/.claude/scripts/gemini-rescue.sh <modelo-base> <effort> <prompt>`, que ejecuta `agy -p "<prompt>" --model <modelo-base>-<effort>` (Antigravity CLI; ids con `agy models`). No uses el CLI `gemini` directo. Neon corre SIEMPRE como orquestador de agy (`gemini-pro-orchestrator-neon`, sin effort): planea y revisa él y delega la ejecución en subagentes Helium high; `GEMINI_ORCH=0` lo llama directo. El orden de cada tier además se adapta a la presión semanal de cada suscripción (Claude, Codex, Gemini): `phoenix-pressure.sh <proveedor>`, `set <proveedor> <pct>`.

**Sesiones en paralelo:** cuando el spec se puede partir en tareas que no tocan los mismos archivos, escribe una tarea por archivo (`<nombre>.md`) y corre `~/.claude/scripts/phoenix-fanout.sh <carpeta_de_tareas> [repo]`: cada tarea corre a la vez en su propio worktree (rama `px/<nombre>`) con su constructor y su juez, dos rondas como mucho. Estado, hallazgos y bitácoras en `.git/phoenix/fanout/`. Para corregir el rumbo de una, deja `<nombre>.coach` junto a la tarea y vuelve a correr (las que ya tienen PASS se saltan). `phoenix-fanout.sh --integrate <carpeta>` une las ramas con PASS y corre un juez final sobre el conjunto.

### 3.1 Delegación Adaptativa por Presión de Cuota
**Regla invariable: Claude es siempre el orquestador y el punto de partida.** Los tiers de orquestación (`ARCHITECT`, `FRONTIER`) nunca se degradan: a cualquier presión, Claude planea, define contratos, abre sesiones y subsesiones y sintetiza. Lo que se adapta es **quién ejecuta**, no quién decide.

El router mide la **presión** de cada suscripción (Claude, Codex, Gemini) = cuota semanal consumida ÷ fracción de la semana transcurrida (`~/.claude/scripts/phoenix-pressure.sh <proveedor>`), y ordena cada tier por `lugar × quota.rank_weight (0.3) + presión`: el primer lugar cede si va más acelerado que el siguiente, para usar las tres parejo.

| Presión de un proveedor | Qué pasa con él en el tier |
| :--- | :--- |
| `< 1.0` (holgada) | Compite con su lugar + presión. |
| `>= 1.0` (proyectado a agotarse antes del reset) | Baja al final. Si es Claude, reserva sus subagentes para tareas atómicas (<15 turnos). |
| `>= 1.5` (riesgo máximo) | Sale del tier (salvo que no quede nadie). Si es Claude: solo planea y abre subsesiones; cero subagentes Claude. |

- Dato real: `phoenix-pressure.sh set <claude|codex|gemini> <pct>`. Sin él: Codex se lee de sus sesiones, Claude se estima con los tokens locales, y un proveedor sin dato (p. ej. Gemini) toma el promedio de los que sí lo tienen.
- Inspecciona la cadena resuelta sin gastar cuota: `PHOENIX_DRY_RUN=1 smart-rescue.sh <TIER> <prompt_file>`.

### 4. Higiene de Cuota y Retorno
- **Umbral de los 3 archivos:** Si conoces la ruta exacta de 1–2 archivos `<150` líneas, léelos directo; delega cuando haya incertidumbre, `>=3` archivos o logs verbosos.
- **Cero colisiones:** Nunca asignes el mismo archivo a dos `batch-worker` en paralelo.
- **Retorno comprimido:** Todo subagente o subsesión devuelve únicamente `ruta:línea` (o rama/commit), estado `PASS/FAIL` y resumen en `<=200` palabras.

### 5. Skills de Superpowers (sólo estas cinco)
- `brainstorming` (spec, en Completo), `writing-plans` (plan, en Completo), `test-driven-development` (Estándar y Completo), `systematic-debugging` (causa no clara), `verification-before-completion` (antes de cerrar).
- **No se usan** `subagent-driven-development` ni `requesting-code-review`: agregan una revisión por tarea y otra final encima del juez.
- Construir es por tiers (`BUILDER`/`WORKER`): las tareas de código van a `feature-builder` (lógica/features) o `batch-worker` (tests/boilerplate). Sin revisión por tarea: la verificación es `test-runner` y el juez.
<!-- INDUCTA-PHOENIX:END -->

Si el proyecto no tiene `docs/juez.md`, el bloque se aplica igual, pero el ciclo de vida y el juez siguen el flujo anterior (`REVIEWER` una vez por rama, en su commit final, también en lo Trivial).

## Paso 5: Reporte Final
Confirma que `~/.claude/scripts/smart-rescue.sh`, `~/.claude/scripts/phoenix-skeleton.sh` y `~/.claude/phoenix-models.json` existen y reporta en menos de 10 líneas el stack detectado, comandos vinculados, si `docs/juez.md` quedó creado y archivos creados.
