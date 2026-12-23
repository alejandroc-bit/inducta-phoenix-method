# Phoenix: contexto por carpetas y juez acotado

Nivel: Completo. Estado: aprobado el 2026-12-23; R12 y R13 aprobados en la sesión de implementación.

## Objetivo
Planear con el modelo inteligente, construir con los baratos y juzgar una vez que nada se rompió, leyendo poco.

## Estructura de cada proyecto
```
CLAUDE.md / AGENTS.md      Mapa corto: qué es y dónde está cada cosa. Siempre se lee.
CONTEXT.md                 Ruteo: "si vas a tocar X, lee Y". Se lee al entrar.
docs/
  norte.md                 A dónde va el proyecto, para quién, qué no se va a hacer.
  juez.md                  Usos reales, qué bloquea, comandos de prueba, excepciones aceptadas.
  decisiones.md            Una línea por decisión: fecha, qué, por qué.
  areas/<area>.md          Cómo funciona hoy esa parte, qué no puede romperse, sus pruebas.
  specs/<fecha>-<cambio>.md  Un cambio: objetivo, requisitos, qué no debe cambiar.
```
Se toma de ICM (RinDig/Interpretable-Context-Methodology) la carga por capas: cada agente lee sólo lo de su paso. No se toman sus carpetas numeradas por etapa, que son para flujos de un solo agente.

## Ciclo de vida de una petición
1. Llega la petición. El coach la clasifica: Trivial, Estándar o Completo.
2. Se compara con `norte.md`. Si se sale del alcance, se pregunta antes.
3. Se escribe `specs/<fecha>-<cambio>.md` (Trivial no lleva).
4. Se construye y se prueba.
5. El juez revisa (Trivial no).
6. Al pasar, **lo que queda vigente se escribe en `areas/<area>.md`** y la decisión en `decisiones.md`. El spec queda como historia y nadie lo vuelve a leer por defecto.

## Quién hace qué y qué lee

| Paso | Quién | Lee | Entrega |
|---|---|---|---|
| Mapa | Scout (Haiku → Luna → Hydrogen) | CONTEXT.md y el área | Hechos, máx. una página |
| Plan | Architect (Opus, cede según cuota) | norte, área, mapa | Spec con comprobaciones, contigo |
| Tarea | task-coach (Sonnet) | spec, área | Encargos a builder o worker |
| Construir | Builder (Neon → Astra → Opus) / Worker (Helium → Sol → Haiku) | spec, área, archivos que toca | Código y pruebas en verde |
| Probar | Script o test-runner | comandos de juez.md | Salida guardada |
| Juzgar | Sol → Neon → Opus, agente fresco | juez.md, spec, diff, salida de pruebas | PASS, o FAIL con evidencia |
| Cerrar | Coach | veredicto | Área y decisiones al día |

## Requisitos
- **R1. Juez según tamaño.** Trivial: sólo pruebas. Estándar y Completo: una ronda. *Comprobación:* prueba del router con un cambio de cada nivel.
- **R2. El juez lee cuatro cosas** (juez.md, spec, diff, salida de pruebas). Un scout sólo si pide un dato. *Comprobación:* expediente generado en una prueba.
- **R3. Bloquea sólo con tres datos:** uso real de juez.md que rompe (o seguridad, pérdida o doble envío), cómo reproducirlo y qué se pierde. Si falta uno, es NOTA. *Comprobación:* veredictos de ejemplo.
- **R4. Segunda ronda sólo** en seguridad, pagos o envíos; revisa el arreglo y no abre temas nuevos en archivos sin cambios salvo con una prueba en rojo. En lo demás, el arreglo lleva una prueba que reproduce el fallo. *Comprobación:* prueba del router.
- **R5. Tope.** Tras la segunda ronda decide una persona.
- **R6. Excepciones.** Lo que aceptas se anota en juez.md y no vuelve a reprobar.
- **R7. El contexto no crece solo.** CLAUDE.md, CONTEXT.md y juez.md: máx. 1 página; cada área: máx. 2. *Comprobación:* script que cuenta líneas y avisa.
- **R8. Arranque.** `/inducta-phoenix` crea el esqueleto sin pisar archivos existentes. *Comprobación:* `install-test.sh`.
- **R9. Una corrida en GitHub.** Se sube después del PASS local. *Comprobación:* corridas por unión en el primer proyecto piloto.

## Herramientas integradas
- **R10. Mapa del código con graphify.** Cada proyecto tiene `graphify-out/`. `graphify hook install` lo actualiza en cada commit sin usar modelo. Scouts usan `graphify query`; el plan usa `graphify affected` para llenar "No debe cambiar". El mapa orienta y el código manda. *Comprobación:* tras un commit, el grafo trae el cambio.
- **R11. Skills de Superpowers, sólo estas:** `brainstorming`, `writing-plans`, `test-driven-development`, `systematic-debugging`, `verification-before-completion`. **No** se usan `subagent-driven-development` ni `requesting-code-review`: agregan una revisión por tarea y otra final encima del juez. De GSD se toman ideas, no se instala. *Comprobación:* el bloque Phoenix lo dice y una corrida de prueba no lanza revisores extra.

## Medición y paralelo
- **R12. Medir cada cambio.** El router anota por llamada: rama, tier, modelo, segundos, ronda, resultado y tokens (o `sin_dato`). Topes que aplica el script: rondas, expediente y turnos. Meta: 5 cambios como hoy contra 10 con esto; tiempo <= 1/3 y tokens < 1/2. *Comprobación:* registro generado en una prueba.
- **R13. En paralelo todo lo que se pueda.** Scouts a la vez; tareas sin archivos en común a la vez (`phoenix-fanout.sh`); cada línea de "Comandos de prueba" corre a la vez (lo dependiente va en la misma línea con `&&`). El juez va después de las pruebas porque lee su salida. *Comprobación:* prueba del router con dos comandos.

## No debe cambiar
Matriz de modelos y reparto por cuota; proyectos sin `juez.md` siguen como hoy.

## Fuera de alcance
Los recortes de GitHub Actions del proyecto piloto (van aparte) y los hooks de roles en curso.

## Regreso
Reinstalar Phoenix desde el commit anterior a este cambio y comprobar con `smart-rescue.sh REVIEWER` sobre un spec de prueba.

## Cómo se mide
Piloto en el primer proyecto, 10 cambios: rondas por cambio, minutos de juez, tokens (`phoenix-judge.tsv`), corridas de GitHub y errores que se escaparon.
