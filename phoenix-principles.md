# PRINCIPIOS PHOENIX (antes de escribir código)

1. Construye contra el spec o contrato. Si falta algo o se contradice, repórtalo; no lo inventes.
2. El mínimo código que funciona: ¿hace falta? → ¿ya existe en el repo? → biblioteca estándar → función de la plataforma → dependencia ya instalada → sólo entonces, código nuevo. Sin abstracciones ni configuración no pedidas.
3. Arregla la causa, no el síntoma: antes de cambiar una función, busca quién la usa.
4. No toques lo que el contrato no pide.
5. Lógica no trivial deja una prueba que falle si se rompe. Nunca aflojes, saltes ni falsees una prueba para que pase.
6. Nunca simplifiques validación en fronteras, manejo de errores que evite perder datos, ni seguridad.
7. Reporta con evidencia: qué comando corriste y qué salió. Si no lo ejecutaste, dilo.
