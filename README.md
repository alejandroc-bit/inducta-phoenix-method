# inducta-phoenix-method

Inducta Phoenix es un método para trabajar con varios modelos de código desde Claude Code sin atarse a ninguno. Claude planea y coordina; la ejecución se delega por **nivel de capacidad**, no por nombre de modelo, con relevo automático entre Claude, Codex y Gemini cuando uno falla o se queda sin cuota.

Lo usamos todos los días en [Inducta](https://inducta.io). Es nuestro primer aporte abierto.

## Qué hace

- **Router por niveles.** `smart-rescue.sh <NIVEL> <prompt>` elige el modelo según `phoenix-models.json`. Niveles: `SCOUT`, `WORKER`, `BUILDER`, `REVIEWER`, `ARCHITECT`, `FRONTIER`, `LONG_CONTEXT`, `SECURITY`.
- **Relevo.** Si un proveedor falla, pasa al siguiente. El que falla por cuota se salta 30 minutos.
- **Uso parejo.** El orden de cada tier se adapta a la presión semanal de cada suscripción (Claude, Codex, Gemini): el primer lugar cede si va más acelerado que el siguiente. Codex se lee de su propia cuota; para Claude y Gemini puedes fijar el dato real con `phoenix-pressure.sh set <proveedor> <pct>`.
- **Juez acotado.** Un agente fresco juzga el commit en una copia desechable. Con `docs/juez.md` el juez es una ronda; una segunda sólo si el spec dice `Riesgo: sí`. Sólo bloquea con un uso real que rompe, cómo reproducirlo y qué se pierde; lo demás es NOTA. Tras el tope decide una persona. Sin `docs/juez.md` el juez sigue como antes.
- **Contexto por capas.** `CLAUDE.md` (mapa) → `CONTEXT.md` (ruteo) → `docs/` (norte, juez, decisiones, áreas, specs). Cada agente lee sólo lo de su paso. `phoenix-skeleton.sh` crea el esqueleto sin pisar nada y `phoenix-context-size.sh` avisa si el contexto crece de más.
- **Skills acotadas.** Sólo `brainstorming`, `writing-plans`, `test-driven-development`, `systematic-debugging` y `verification-before-completion`, según el nivel (Trivial, Estándar, Completo). No usa `subagent-driven-development` ni `requesting-code-review`.
- **Mapa y medición.** `graphify-out/` mapea el código (scouts con `graphify query`, plan con `graphify affected`). El router anota cada llamada en `~/.claude/cache/phoenix-medicion.tsv`.
- **Compuertas.** `phoenix-pre-push.sh` y `phoenix-merge.sh` frenan lo que no tiene PASS. El push sólo va tras PASS local y una corrida de CI.
- **Sesiones en paralelo.** Siempre que se pueda: `phoenix-fanout.sh <carpeta_de_tareas>` corre una sesión por tarea, cada una en su propio worktree con su constructor y su juez, y luego integra con un juez final. Los comandos de prueba de `docs/juez.md` también corren a la vez.
- **Selección de modelos con datos.** La skill `inducta-phoenix-actualize` ordena los niveles con el índice público de agentes de código de Artificial Analysis (puntaje contra costo).

## Requisitos

- Requeridos (validados por `install.sh`): `git`, `jq`, `rsync` y `bash`.
- CLIs de proveedores (opcionales): `claude`, `codex` y `agy`. Si falta alguno, `install.sh` avisa sin fallar; el router salta los que no estén en `PATH`.
- `phoenix-models.json` puede ajustarse a los modelos disponibles en tu cuenta.

## Aviso de seguridad

`scripts/gemini-rescue.sh` invoca `agy` con `--dangerously-skip-permissions` (por diseño, necesario para que `agy` no interactivo ejecute comandos y revisiones) y el constructor de Codex corre con `--sandbox=workspace-write`. Por eso los modelos ejecutan comandos sin pedir confirmación; úsalo solo en repositorios y máquinas donde eso sea aceptable, o quita esa bandera.

## Estructura

Las rutas replican `~/.claude`, así instalar es un `rsync` directo.

- `scripts/`: el router (`smart-rescue.sh`, `gemini-rescue.sh`), el recordatorio `UserPromptSubmit` (`scripts/phoenix-reminder.sh`), la guardia `phoenix-gh-guard.sh`, compuertas, utilidades `phoenix-*.sh`, `aa-coding-index.py` y las pruebas.
- `phoenix-models.json`, `phoenix-principles.md`, `phoenix-reviewer.md`, `phoenix-spec-template.md`: configuración y reglas.
- `skills/inducta-phoenix/`, `skills/inducta-phoenix-actualize/`: las skills.
- `agents/`: `Explore`, `batch-worker`, `feature-builder`, `logic-reviewer`, `test-runner`.
- `docs/CLAUDE-global-block.md`: bloque global que `install.sh` inserta y actualiza en `$DEST/CLAUDE.md` entre marcadores `<!-- INDUCTA-PHOENIX:BEGIN -->` y `<!-- INDUCTA-PHOENIX:END -->`.
- `MANIFEST`: lista única de archivos que usan `install.sh`, `uninstall.sh` y `pull-from-home.sh`.
- `install.sh` / `uninstall.sh`: instalador y desinstalador idempotentes con respaldos.

## Instalar

```bash
git clone <url> && cd inducta-phoenix-method && ./install.sh
```

Opciones:

- `./install.sh --dry-run`: muestra qué cambiaría sin escribir nada.
- `./install.sh --force-models`: sobrescribe `phoenix-models.json` existente creando respaldo (`*.bak-AAAA-MM-DD`).

Se instala siempre en `~/.claude`.

Qué hace `install.sh`:

1. Verifica dependencias requeridas (`git`, `jq`, `rsync`) y avisa si falta algún CLI (`claude`, `codex`, `agy`).
2. Copia los archivos de `MANIFEST`.
3. Protege `phoenix-models.json` si ya existe y fue editado, dejando la versión nueva en `phoenix-models.json.nuevo`.
4. Registra en `settings.json` los dos hooks (`UserPromptSubmit` → `phoenix-reminder.sh` y `PreToolUse` con matcher `Bash` → `phoenix-gh-guard.sh`) sin duplicar ni tocar otros hooks o claves.
5. Inserta o actualiza el bloque en `CLAUDE.md` entre `<!-- INDUCTA-PHOENIX:BEGIN -->` y `<!-- INDUCTA-PHOENIX:END -->`.

Es idempotente y crea respaldos (`*.bak-AAAA-MM-DD`) sólo cuando cambia un archivo.

## Actualizar

```bash
git pull && ./install.sh
```

Si editaste `phoenix-models.json` en tu instalación, `install.sh` lo conserva y deja la versión nueva en `phoenix-models.json.nuevo` para que la compares; usa `./install.sh --force-models` si quieres sobrescribirlo (con respaldo). Si editaste otros archivos directo en `~/.claude`, `./pull-from-home.sh` trae esos cambios al repo.

## Desinstalar

```bash
./uninstall.sh
```

Quita los dos hooks de Inducta Phoenix de `settings.json` y el bloque entre marcadores de `CLAUDE.md` (creando respaldo antes de modificar). **No borra los archivos copiados**: los lista en pantalla para que puedas eliminarlos manualmente si lo deseas.

## Pruebas

```bash
bash install-test.sh
scripts/phoenix-test.sh
scripts/phoenix-gate-test.sh
scripts/phoenix-fanout-test.sh
```

No gastan cuota: usan modelos simulados y entornos temporales, y deben terminar con `fallos: 0`. `phoenix-test.sh` lee `~/.claude/phoenix-models.json`; puedes ejecutarla contra un `HOME` temporal ya instalado.

## Estado

Las pruebas cubren el instalador y el router con modelos simulados. El contexto por capas y el juez acotado aún no tienen corridas en un proyecto piloto. Las sesiones en paralelo, el modo orquestador de Gemini (Neon siempre orquesta y delega en Helium; `GEMINI_ORCH=0` lo llama directo) y el orden adaptativo por cuota son nuevos y todavía tienen poco uso real.

## Licencia

MIT. Ver `LICENSE`.
