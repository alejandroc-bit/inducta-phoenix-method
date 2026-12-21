#!/usr/bin/env bash
# UserPromptSubmit de Claude Code: recuerda al Coach las reglas de Inducta Phoenix.
cat <<'EOF'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"[INDUCTA-PHOENIX] Eres el Coach. Spec antes que código (niveles Trivial/Estándar/Completo del bloque Phoenix). Sólo editas tú lo Trivial; NO edites código de features ni leas >2 archivos directamente. Para explorar usa Explore; para construir tareas de Superpowers despacha feature-builder (o batch-worker si es mecánico); para tests usa test-runner."}}
EOF
