#!/usr/bin/env bash
# Inducta Phoenix — esqueleto de contexto por proyecto (R8). Crea sólo lo que falta; nunca pisa un archivo.
# Uso: phoenix-skeleton.sh [carpeta_del_proyecto]   (por omisión, la carpeta actual)
set -u
DIR=${1:-.}
mkdir -p "$DIR" || { echo "no se pudo crear $DIR" >&2; exit 1; }
DIR=$(cd "$DIR" && pwd -P)
CREATED=""; KEPT=""

# put RUTA: escribe el contenido de stdin sólo si RUTA no existe.
put() {
  local rel=$1
  if [ -e "$DIR/$rel" ]; then
    KEPT="$KEPT $rel"; cat >/dev/null
  else
    mkdir -p "$(dirname "$DIR/$rel")" && cat > "$DIR/$rel"
    CREATED="$CREATED $rel"
  fi
}

put CONTEXT.md <<'EOF'
# Contexto: dónde tocar qué

Lee esta tabla al entrar. Una fila por zona del proyecto.

| Si vas a tocar | Lee | Prueba con |
|---|---|---|
| [zona 1] | [archivo o docs/areas/zona1.md] | [comando] |
| [zona 2] | [archivo o docs/areas/zona2.md] | [comando] |
EOF

put CLAUDE.md <<'EOF'
# [Nombre del proyecto]

[Una frase: qué es y para quién.]

## Mapa
- Código: [carpetas principales y para qué sirve cada una].
- Ruteo por tarea: `CONTEXT.md`.
- Hacia dónde va: `docs/norte.md`.
- Reglas del juez: `docs/juez.md`.
- Decisiones: `docs/decisiones.md`.
EOF

put docs/norte.md <<'EOF'
# Norte

## A dónde va el proyecto
[Dos o tres líneas.]

## Para quién
[Usuario o cliente principal.]

## Qué no se va a hacer
- [Límite 1.]
EOF

put docs/juez.md <<'EOF'
# Juez: reglas del proyecto

## Usos reales
[Cómo se usa el proyecto de verdad: quién, cuándo, con qué datos.]

## Qué bloquea
[Lo que no puede pasar aunque las pruebas pasen: pérdida de datos, seguridad, contratos de API.]

## Comandos de prueba
Una línea por comando. Las líneas corren en paralelo; lo que depende de otro va en la misma línea con `&&`.

```
```

## Excepciones aceptadas
[Lo que el juez no debe marcar, con fecha y motivo.]
EOF

put docs/decisiones.md <<'EOF'
# Decisiones

Una línea por decisión: fecha, qué se decidió, por qué.

- [AAAA-MM-DD] [Decisión] — [motivo].
EOF

put docs/areas/.gitkeep </dev/null
put docs/specs/.gitkeep </dev/null

echo "creados:${CREATED:- ninguno}"
echo "conservados:${KEPT:- ninguno}"

# graphify (R10): nunca falla el esqueleto por esto.
if command -v graphify >/dev/null 2>&1; then
  if [ -d "$DIR/.git" ] || git -C "$DIR" rev-parse --git-dir >/dev/null 2>&1; then
    if (cd "$DIR" && graphify hook install >/dev/null 2>&1); then
      echo "graphify: hook instalado en $DIR"
    else
      echo "aviso: graphify hook install no terminó bien en $DIR; corre el comando a mano"
    fi
  else
    echo "aviso: $DIR no es un repo git; graphify hook install omitido"
  fi
else
  echo "aviso: graphify no está en PATH; hook omitido"
fi
exit 0
