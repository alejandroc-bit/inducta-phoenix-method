# inducta-phoenix-method

Inducta Phoenix es un método para trabajar con varios modelos de código desde Claude Code sin atarse a ninguno. Claude planea y coordina; la ejecución se delega por **nivel de capacidad**, no por nombre de modelo, con relevo automático entre Claude, Codex y Gemini cuando uno falla o se queda sin cuota.

Lo usamos todos los días en [Inducta](https://inducta.io). Es nuestro primer aporte abierto.

## Qué hace

- **Router por niveles.** `smart-rescue.sh <NIVEL> <prompt>` elige el modelo según `phoenix-models.json`. Niveles: `SCOUT`, `WORKER`, `BUILDER`, `REVIEWER`, `ARCHITECT`, `FRONTIER`, `LONG_CONTEXT`, `SECURITY`.
- **Relevo.** Si un proveedor falla, pasa al siguiente. El que falla por cuota se salta 30 minutos.
- **Uso parejo.** El orden de cada tier se adapta a la presión semanal de cada suscripción (Claude, Codex, Gemini): el primer lugar cede si va más acelerado que el siguiente. Codex se lee de su propia cuota; para Claude y Gemini puedes fijar el dato real con `phoenix-pressure.sh set <proveedor> <pct>`.
- **Juez independiente.** Ningún cambio está hecho sin `smart-rescue.sh REVIEWER <spec>`: un agente fresco juzga el commit contra el contrato, en una copia desechable. Sólo los hallazgos bloqueantes dan FAIL. Tras 2 FAIL seguidos el router se detiene y decide una persona.
- **Compuertas.** `phoenix-pre-push.sh` y `phoenix-merge.sh` frenan lo que no tiene PASS.
- **Sesiones en paralelo.** `phoenix-fanout.sh <carpeta_de_tareas>` corre una sesión por tarea, cada una en su propio worktree con su constructor y su juez, y luego integra con un juez final.
- **Selección de modelos con datos.** La skill `inducta-phoenix-actualize` ordena los niveles con el índice público de agentes de código de Artificial Analysis (puntaje contra costo).

## Requisitos

- Claude Code, `git`, `jq`, `rsync`, bash.
- Opcionales, para el relevo: Codex CLI (`codex`) y Antigravity CLI (`agy`).
- Los nombres de modelo de `phoenix-models.json` son los nuestros de hoy. Ajústalos a lo que tu cuenta tenga.

## Aviso de seguridad

`gemini-rescue.sh` llama a `agy` con `--dangerously-skip-permissions`, y el constructor de Codex corre con `--sandbox=workspace-write`. Eso significa que un modelo ejecuta comandos sin pedirte permiso. Úsalo sólo en repositorios y máquinas donde eso sea aceptable, o quita esa bandera.

## Estructura

Las rutas replican `~/.claude`, así instalar es un rsync directo.

- `scripts/`: el router (`smart-rescue.sh`, `gemini-rescue.sh`), compuertas y utilidades `phoenix-*.sh`, `aa-coding-index.py` y las pruebas.
- `phoenix-models.json`, `phoenix-principles.md`, `phoenix-reviewer.md`, `phoenix-spec-template.md`: configuración y reglas.
- `skills/inducta-phoenix/`, `skills/inducta-phoenix-actualize/`: las skills.
- `agents/`: Explore, batch-worker, feature-builder, logic-reviewer, test-runner.
- `docs/CLAUDE-global-block.md`: el bloque que va en tu `~/.claude/CLAUDE.md`. No se instala solo; cópialo tú.
- `MANIFEST`: lista única de archivos que usan `install.sh` y `pull-from-home.sh`.

## Instalar

```
./install.sh --dry-run   # muestra qué cambiaría
./install.sh             # copia a ~/.claude; respalda lo que cambia como *.bak-AAAA-MM-DD; no borra nada
```

## Actualizar

1. Edita en el repo.
2. Corre las pruebas.
3. `./install.sh`.
4. `git commit`.

Si editaste directo en `~/.claude`, `./pull-from-home.sh` trae esos cambios al repo.

## Pruebas

```
scripts/phoenix-test.sh
scripts/phoenix-gate-test.sh
scripts/phoenix-fanout-test.sh
```

No gastan cuota: los modelos son simulados. Deben terminar con `fallos: 0`. `phoenix-test.sh` lee `~/.claude/phoenix-models.json`, así que instala antes de correrla.

## Estado

Las pruebas cubren el router con modelos simulados. Las sesiones en paralelo, el modo orquestador de Gemini (Neon siempre orquesta y delega en Helium; `GEMINI_ORCH=0` lo llama directo) y el orden adaptativo por cuota son nuevos y todavía tienen poco uso real.

## Licencia

MIT. Ver `LICENSE`.
