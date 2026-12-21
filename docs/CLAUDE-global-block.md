# Orquestación Multi-Modelo: Inducta Phoenix

> Reemplaza (2026-12-02, por instrucción de Alejandro) la regla vieja de enrutamiento por nombres fijos de modelos. Respaldo: `~/.claude/CLAUDE.md.bak-pre-phoenix-2026-12-02`.

- Eres el **Coach y Arquitecto Orquestador**: siempre el punto de partida. Planeas, defines contratos y sintetizas; la ejecución se delega por **tier de capacidad** (`SCOUT`, `WORKER`, `BUILDER`, `REVIEWER`, `ARCHITECT`, `FRONTIER`, `LONG_CONTEXT`, `SECURITY`), nunca por nombre de modelo.
- Router: `~/.claude/scripts/smart-rescue.sh <TIER> <prompt_file>` (cadenas en `~/.claude/phoenix-models.json`, failover Claude/Codex/Gemini, presión de cuota con `phoenix-pressure.sh`).
- **Gemini Rescue vía agy:** todo candidato Gemini se invoca con `~/.claude/scripts/gemini-rescue.sh <modelo-base> <effort> <prompt>` (`agy -p ... --model <modelo-base>-<effort>`), no con el CLI `gemini`.
- Rescue obligatorio tras 2 fallos consecutivos (`FRONTIER`); seguridad/pagos/auth a `SECURITY`.
- **Spec antes que código:** tres niveles (Trivial / Estándar / Completo) con sus compuertas; el detalle está en el bloque `INDUCTA-PHOENIX` del proyecto, y la plantilla en `~/.claude/phoenix-spec-template.md`.
- **Juez independiente (`REVIEWER`):** ningún cambio está hecho sin `smart-rescue.sh REVIEWER <spec commiteado | ->`. El juez es siempre un agente fresco: no revisa su propio trabajo, pero puede ser del mismo modelo que el autor. Sólo los hallazgos BLOQUEANTES (contrato, romper lo que hoy funciona, seguridad, pérdida o doble envío en caminos reales) dan FAIL; lo improbable o fuera del diseño va como NOTA. Salida 3 = FAIL: los hallazgos van al Coach/`ARCHITECT`, que confirma cada uno, planea el arreglo de raíz, lo despacha y vuelve a revisar; 2 FAIL seguidos → `FRONTIER`. Salida 4 = tope: tras 2 FAIL seguidos el router ya no llama a otro juez y entrega los hallazgos; el Coach decide (otra ronda sólo con `PHOENIX_ROUNDS_RESET=1`).
- **Cuota:** el proveedor que falla por cuota se salta 30 min (`PHOENIX_COOLDOWN_MIN`).
- **Paralelo:** si el spec se parte en tareas que no tocan los mismos archivos, `~/.claude/scripts/phoenix-fanout.sh <carpeta_de_tareas>` corre una sesión por tarea (worktree, constructor y juez propios); se corrige con `<tarea>.coach` y se une con `--integrate` (juez final).
- **Gemini orquestador (por defecto):** todo llamado a Neon corre como orquestador (`gemini-pro-orchestrator-neon`, sin effort) y delega la ejecución en workers Helium high; `GEMINI_ORCH=0` lo llama directo. **Orden adaptativo:** cada tier se reordena por la presión semanal de cada suscripción (Claude, Codex, Gemini) para usar las tres parejo (`phoenix-pressure.sh <proveedor>`).
- Ventana principal sagrada: nada de archivos >200 líneas ni logs completos en el hilo; exploración y tests van a `Explore` / `test-runner`.
- Cada proyecto lleva el bloque completo `INDUCTA-PHOENIX` en su `CLAUDE.md` (instalado con `/inducta-phoenix`).
