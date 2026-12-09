# CLAUDE.md

Repositorio de práctica de la Sesión 1 del curso de Claude Code (TI de EDF). Simula los
scripts operativos de un equipo de TI: respaldos, rotación de logs y notificaciones.
Todos los datos son ficticios, incluidos los secretos que están versionados a propósito.

## Convenciones
- Todo en español: comentarios, mensajes de commit y documentación.
- Scripts en bash con `set -euo pipefail`, que funcionen en macOS (bash 3.2 y grep BSD),
  Linux y Git Bash: nada de `declare -A`, `mapfile`, `grep -P`, `\s` ni `\b`.
- Las credenciales se leen de variables de entorno; nunca se escriben en el código.
- Trabaja en una rama, nunca directo en `main`.

## Restricciones
- No leas, muestres ni copies secretos: archivos `.env*`, `llaves/`, `~/.ssh/`, ni valores
  de contraseñas o tokens. Para saber si una variable existe, revisa su nombre, no su valor.
- `.claude/settings.json` ya niega la lectura de esos archivos; no lo debilites.

## Antes de cada commit
- Corre `./scripts/revisa-secretos.sh`. Hoy debe dar exactamente los 9 hallazgos sembrados
  (2 archivo-env, 1 llave-privada, 3 token-conocido, 3 contrasena; detalle en
  `docs/hallazgos-sesion1.md`). Si aparece cualquier otro, no hagas commit y avísame.
- Si cambiaste `scripts/revisa-secretos.sh`, corre también `./scripts/prueba-revisa-secretos.sh`.
