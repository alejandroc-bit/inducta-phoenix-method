# Spec: git clone + ./install.sh deja todo funcionando, para cualquier usuario

Trabaja SOLO dentro de este repositorio (directorio actual). No escribas en ~/.claude real: toda prueba usa CLAUDE_HOME y HOME temporales. No hagas commit.

## Contrato
1. `install.sh [--dry-run]` (bash 3.2 de macOS y Linux, jq):
   - Primero revisa `git`, `jq`, `rsync`; si falta alguno, lo nombra y sale 1 sin escribir. Avisa (sin fallar) qué CLIs de `claude`, `codex`, `agy` faltan.
   - Copia MANIFEST como hoy (con respaldo), EXCEPTO que un `phoenix-models.json` ya existente y distinto NO se sobrescribe (deja la versión nueva como `phoenix-models.json.nuevo` y avisa). `--force-models` lo sobrescribe con respaldo.
   - Registra en `$DEST/settings.json` dos hooks sin duplicar y sin tocar otros: UserPromptSubmit (recordatorio `[INDUCTA-PHOENIX]`, desde un script nuevo `scripts/phoenix-reminder.sh`, añadido al MANIFEST) y PreToolUse matcher `Bash` -> `scripts/phoenix-gh-guard.sh`. Las rutas apuntan a $DEST. Si ya hay un hook cuyo comando contiene `INDUCTA-PHOENIX` o `phoenix-gh-guard.sh`/`phoenix-reminder.sh`, no añade otro (un recordatorio antiguo inline se reemplaza). settings.json ausente se crea; JSON inválido = error sin tocarlo. Respaldo antes de cambiarlo. Si DEST tiene espacios, debe funcionar.
   - Inserta o actualiza `docs/CLAUDE-global-block.md` en `$DEST/CLAUDE.md` entre `<!-- INDUCTA-PHOENIX:BEGIN -->` y `<!-- INDUCTA-PHOENIX:END -->`, preservando todo lo demás. Si ya existe el encabezado `# Orquestación Multi-Modelo: Inducta Phoenix` sin marcadores, no lo duplica: avisa. Marcadores incompletos = no tocar y avisar.
   - Idempotente: segunda corrida sin cambios ni respaldos nuevos. `--dry-run` no escribe nada.
2. `uninstall.sh`: quita los dos hooks y el bloque entre marcadores (con respaldo). No borra archivos copiados (los lista).
3. Sin referencias personales en scripts, skills, docs/CLAUDE-global-block.md y README: "Alejandro" -> "el usuario"; quita fechas de órdenes y rutas de respaldos personales. No toques `docs/specs/`. El recordatorio dice "Coach" sin nombre de modelo.
4. `scripts/gemini-rescue.sh`: el comportamiento NO cambia (sigue usando --dangerously-skip-permissions; decisión del dueño). Documéntalo claro en el README como advertencia.
5. README: instalar = `git clone <url> && cd inducta-phoenix-method && ./install.sh`; actualizar = `git pull && ./install.sh`; desinstalar; requisitos.
6. Prueba nueva `install-test.sh` en la raíz, sin red ni cuota, con HOME/CLAUDE_HOME temporales: instalación limpia, idempotencia, hooks ajenos preservados, models editado preservado, dry-run no escribe, uninstall. Tras una instalación limpia, `PHOENIX_DRY_RUN=1 smart-rescue.sh SCOUT prompt.md` funciona con un archivo de prompt existente. Sin ese argumento, `PHOENIX_DRY_RUN=1 smart-rescue.sh SCOUT` sale con código 1 y muestra el mensaje de uso `[ERROR] Falta el archivo de prompt.`. Comprueba además que si `codex`/`agy` no están en PATH el router salta al siguiente candidato (con `claude` simulado); si hoy no lo hace, arréglalo con el cambio mínimo en smart-rescue.sh.
Termina con `bash install-test.sh` y `bash scripts/phoenix-test.sh` (con HOME temporal ya instalado) en `fallos: 0`. Resume en 8 líneas.

## Ronda 2: arreglos de raíz a hallazgos del juez (FAIL sobre ba4b100)
Trabaja solo en este repo, con HOME/CLAUDE_HOME temporales, sin commit. Cada punto lleva su prueba en install-test.sh que falle antes del arreglo.
1. Con `CLAUDE_HOME` distinto de `$HOME/.claude`, todo script instalado debe funcionar sin variables extra: cada script de `scripts/` que lea `$HOME/.claude` para archivos de Phoenix (registro, principios, revisor, scripts hermanos, cache, uso) resuelve su raíz desde la ubicación del propio script (padre de `scripts/`). Credenciales/datos de otros CLIs (`~/.codex`, `~/.claude/projects`) no cambian. Prueba: instalar en otro destino y correr `PHOENIX_DRY_RUN=1 smart-rescue.sh SCOUT prompt.md` con un archivo existente y `phoenix-pressure.sh`.
2. `install.sh --dry-run` no escribe nada en disco, ni temporales, y funciona con `TMPDIR` inexistente.
3. Migración de settings.json: hooks Phoenix (recordatorio inline o por script, guard) que apunten a otro destino o forma vieja se normalizan a exactamente UNO de cada, con la ruta actual; hooks ajenos intactos (también los que compartan grupo).
4. CLAUDE.md: instalar/actualizar/desinstalar no cambia ni un byte del texto ajeno (incluye líneas en blanco previas al bloque y final sin salto). Prueba con `cmp`.
5. La prueba del guard en destino con espacios falla si el comando está vacío.
Termina con install-test.sh, phoenix-test.sh y phoenix-gate-test.sh en `fallos: 0`.
