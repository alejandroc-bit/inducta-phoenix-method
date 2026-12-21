#!/usr/bin/env bash
# Gemini Rescue vía agy (Antigravity CLI). Uso: gemini-rescue.sh <modelo-base> <effort> <prompt>
# Ej.: gemini-rescue.sh gemini-4-neon xhigh "diagnostica X"  ->  agy --model gemini-4-neon-xhigh
# Neon (gemini-4-neon) corre SIEMPRE como orquestador (gemini-pro-orchestrator-neon) con workers Helium. GEMINI_ORCH=0 lo llama directo.
# Sin shell de login (ssh directo en el servidor) ~/.local/bin no está en PATH.
PATH="$PATH:$HOME/.local/bin"
# Autorizado por Alejandro (19 dic 2026): siempre sin permisos. Sin esto, agy sin interfaz no puede correr comandos y el juez falla.
# Neon orquestador (default desde 20 dic 2026, orden de Alejandro): el orquestador de agy planea y delega la ejecución en subagentes Helium.
# El modelo orquestador no acepta effort.
if [ "${GEMINI_ORCH:-1}" != "0" ] && [ "$1" = "gemini-4-neon" ]; then
  exec agy -p "Eres el orquestador: planea y revisa tú. Delega cada paso de ejecución con define_subagent / invoke_subagent usando el modelo gemini-helium-high. Al terminar entrega sólo el resultado final.

$3" --model gemini-pro-orchestrator-neon --dangerously-skip-permissions
fi
exec agy -p "$3" --model "$1-$2" --dangerously-skip-permissions
