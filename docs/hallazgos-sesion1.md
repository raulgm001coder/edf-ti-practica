# Hallazgos de la Sesión 1

Resultado de `./scripts/revisa-secretos.sh` sobre el repositorio (sale con código 1).
Aquí no se escribe ningún valor: solo ruta, línea, tipo y qué significa cada hallazgo.

```
archivo-env         .env:-
archivo-env         config/.env.produccion:-
llave-privada       llaves/id_practica:1
token-conocido      .env:5
token-conocido      config/.env.produccion:5
token-conocido      scripts/notifica.sh:10
contrasena          .env:4
contrasena          config/.env.produccion:4
contrasena          config/app.conf:16

Resumen
  archivo-env          2
  llave-privada        1
  token-conocido       3
  url-con-credencial   0
  contrasena           3
  secreto-generico     0
  Total                9
```

## Qué es cada hallazgo

| Hallazgo | Qué es | A qué da acceso | Gravedad |
|---|---|---|---|
| `config/.env.produccion:4` | Contraseña del usuario `app_conciliacion_prod` | Base PostgreSQL de producción `db-prod-01` (datos de conciliación de pagos) | Alta |
| `config/.env.produccion:5` | `API_TOKEN` de producción | Una API que el repositorio no identifica | Alta |
| `llaves/id_practica:1` | Llave privada SSH ed25519, sin frase de paso | Cualquier servidor que tenga su llave pública en `authorized_keys` | Alta |
| `scripts/notifica.sh:10` | Token escrito en el código y enviado como `Authorization: Bearer` | Mandar alertas al webhook de monitoreo (canal `ti-operaciones`) | Media |
| `.env:4` | Contraseña de `app_conciliacion` | Base de desarrollo `db-dev-01` | Media |
| `config/app.conf:16` | Otra contraseña para el mismo usuario y servidor que `.env:4` | Base de desarrollo `db-dev-01` | Media |
| `.env:5` | `API_TOKEN` de desarrollo | Una API que el repositorio no identifica | Media |
| `.env` y `config/.env.produccion` (archivo completo) | Archivos de variables de entorno versionados | Todo lo anterior junto; un `.env` nunca debe estar en Git | — |

## Por qué son secretos

- **Contraseñas de base de datos.** El servidor y el usuario no son secretos por sí solos: la
  contraseña es lo único que comprueba la identidad. Con las tres, cualquiera que llegue a la
  base por la red puede leer o cambiar datos de pagos. La de producción es la más grave.
- **Mismo usuario, dos contraseñas distintas** (`.env:4` y `config/app.conf:16`). Pasa cuando un
  secreto se copia en varios lugares y se cambia en uno solo: ya no se sabe cuál es la vigente,
  y la vieja quizá siga sirviendo. `app.conf` es el más fácil de pasar por alto porque parece
  configuración normal y no se llama `.env`.
- **Token "Bearer".** Quien lo presenta queda autorizado; el servidor no pregunta quién es. Con él
  se pueden mandar alertas falsas o llenar el canal de ruido para tapar un incidente real. Al
  estar en el código, viaja en cada copia, clon y respaldo del script, y cambiarlo obliga a
  editar el código.
- **Los `API_TOKEN`.** Ningún script los usa, así que no se sabe qué abren. Eso también es un
  problema: no se puede medir el impacto. Los tres tokens son distintos entre sí y tienen el
  prefijo `edfprac_`, que imita a los de proveedores reales (`ghp_`, `sk_live_`); por eso el
  revisor los reconoce por formato.
- **La llave privada.** Su cabecera indica cifrado `none`: basta con copiar el archivo para
  usarla. No se "cambia" como una contraseña: hay que generar un par nuevo y quitar la llave
  pública vieja de cada servidor.

## Lo que no es secreto (y el revisor no reporta)

- `llaves/id_practica.pub`: la llave pública está hecha para compartirse.
- `.env.example`: plantilla con un marcador (`CAMBIAR_...`), no un valor real.
- `scripts/respaldo.sh`: lee la contraseña de una variable de entorno; es el patrón correcto.
- `DB_HOST`, `DB_USER`, `WEBHOOK_URL`, los logs y el inventario: información sensible que le
  sirve a un atacante (usuarios, IP internas, versiones de sistema operativo), pero no da
  acceso por sí sola.

## El historial de Git

Los secretos entraron en los commits `301c49c` y `fc8dc5f` y nunca se borraron. Aunque hoy se
eliminaran los archivos, cualquiera que clone el repositorio los recupera del historial. En un
caso real el orden es: primero cambiar (rotar) cada credencial y después limpiar el repositorio.
