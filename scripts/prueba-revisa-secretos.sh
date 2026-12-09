#!/usr/bin/env bash
# prueba-revisa-secretos.sh - Prueba revisa-secretos.sh con casos armados en una carpeta temporal.
# Uso: ./scripts/prueba-revisa-secretos.sh     (sale con 0 si todo pasa, 1 si algo falla)
#
# Los "secretos" de prueba se arman por partes al correr la prueba, para que este
# archivo no aparezca como hallazgo cuando se revisa el repositorio.
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
REVISOR="$RAIZ/scripts/revisa-secretos.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FALLAS=0
ok()    { echo "ok    $1"; }
falla() { echo "FALLA $1"; FALLAS=$((FALLAS + 1)); }

# Cadena testigo: va dentro de cada secreto falso y nunca debe salir en pantalla.
T="TESTIGO7Q"
G="-----"   # guiones de la cabecera de una llave

# --- Casos --------------------------------------------------------------------
C="$TMP/caso"
mkdir -p "$C/config" "$C/llaves" "$C/src" "$C/scripts" "$C/.git" "$C/node_modules/x" "$C/con espacios"

# Positivos
printf 'DB_HOST=db.local\nDB_PASSWORD=%s\n' "${T}valor1"                > "$C/.env"
printf '[base]\nusuario = app\npassword = %s\n' "${T}clave9"            > "$C/config/app.conf"
printf 'API_TOKEN=edfprac_%s\n' "${T}abcdefghijklmnop"                  > "$C/config/servicio.conf"
printf '%sBEGIN OPENSSH PRIVATE KEY%s\nAAAA%s\n%sEND OPENSSH PRIVATE KEY%s\n' \
  "$G" "$G" "$T" "$G" "$G"                                              > "$C/llaves/id_prueba"
printf 'clave de acceso AKIA%s1234567\n' "$T"                           > "$C/src/aws.txt"
printf 'const t = "eyJhbGciOiJIUzI1.eyJ%sabc.firma%sxyz";\n' "$T" "$T" > "$C/src/jwt.js"
printf 'postgres://app:%s@db.local:5432/base\n' "${T}x9"                > "$C/src/conexion.txt"
printf 'import os\napi_key = "%s"\n' "${T}abcdef"                       > "$C/src/app.py"
printf 'secret_key = %s\n' "${T}espacios"                               > "$C/con espacios/mi archivo.conf"
printf 'password = %s\r\n' "${T}crlf"                                   > "$C/src/crlf.conf"
printf '# configuraci\363n\npassword = %s\n' "${T}latin"                > "$C/src/latin1.conf"

# Negativos: no deben salir
printf 'DB_PASSWORD=CAMBIAR_AQUI\n'                                     > "$C/config/.env.example"
printf 'ssh-ed25519 AAAAC3Nza%s prueba@local\n' "$T"                    > "$C/llaves/id_prueba.pub"
printf 'password = os.environ["DB_PASSWORD"]\ntoken = request.args.get("t")\n' > "$C/src/lee_variables.py"
printf 'password = "cambiame123"\napi_key = "<tu-api-key-aqui>"\n'      > "$C/src/ejemplo.py"
printf 'PGPASSWORD="$DB_PASSWORD" pg_dump\n: "${DB_PASSWORD:?falta}"\n' > "$C/scripts/bien.sh"
printf 'password = %s\0\001\002' "${T}binario"                         > "$C/src/datos.bin"
printf 'password = %s\n' "${T}git"                                      > "$C/.git/config"
printf 'token: %s\n' "${T}modulos"                                      > "$C/node_modules/x/config.yml"

ESPERADOS='archivo-env|.env:-
contrasena|.env:2
contrasena|config/app.conf:3
token-conocido|config/servicio.conf:1
llave-privada|llaves/id_prueba:1
token-conocido|src/aws.txt:1
token-conocido|src/jwt.js:1
url-con-credencial|src/conexion.txt:1
secreto-generico|src/app.py:2
secreto-generico|con espacios/mi archivo.conf:1
contrasena|src/crlf.conf:1
contrasena|src/latin1.conf:2'

# --- 1. Hallazgos exactos y código de salida 1 ---------------------------------
rc=0
SALIDA="$(cd "$C" && bash "$REVISOR" . 2>&1)" || rc=$?
[ "$rc" -eq 1 ] && ok "con hallazgos sale con 1" || falla "con hallazgos salió con $rc (se esperaba 1)"

# Normalizar "tipo   ruta:línea" a "tipo|ruta:línea" (solo la tabla, hasta la línea vacía)
OBTENIDOS=""
while IFS= read -r linea; do
  [ -z "$linea" ] && break
  read -r tipo ubicacion <<EOF
$linea
EOF
  OBTENIDOS="$OBTENIDOS$tipo|$ubicacion
"
done <<EOF
$SALIDA
EOF

N_ESPERADOS=0
while IFS= read -r esperado; do
  N_ESPERADOS=$((N_ESPERADOS + 1))
  case "$OBTENIDOS" in
    *"$esperado"*) ok "encontró $esperado" ;;
    *)             falla "no encontró $esperado" ;;
  esac
done <<EOF
$ESPERADOS
EOF

N_OBTENIDOS="$(printf '%s' "$OBTENIDOS" | grep -c '|' || true)"
if [ "$N_OBTENIDOS" -eq "$N_ESPERADOS" ]; then
  ok "sin hallazgos de más ($N_OBTENIDOS)"
else
  falla "se esperaban $N_ESPERADOS hallazgos y salieron $N_OBTENIDOS:"
  printf '%s' "$OBTENIDOS" | sed 's/^/        /'
fi

# --- 2. Nunca imprime un valor ------------------------------------------------
case "$SALIDA" in
  *"$T"*) falla "la salida contiene la cadena testigo: se filtró un valor" ;;
  *)      ok "la salida no contiene ningún valor" ;;
esac

# --- 3. Códigos de salida -----------------------------------------------------
mkdir -p "$TMP/vacia"
rc=0; bash "$REVISOR" "$TMP/vacia" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 0 ] && ok "carpeta sin hallazgos sale con 0" || falla "carpeta sin hallazgos salió con $rc"

rc=0; bash "$REVISOR" "$TMP/no-existe" >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] && ok "carpeta inexistente sale con 2" || falla "carpeta inexistente salió con $rc"

rc=0; bash "$REVISOR" a b >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] && ok "dos argumentos sale con 2" || falla "dos argumentos salió con $rc"

# --- 4. Los scripts del repo no se detectan a sí mismos --------------------------
rc=0
PROPIOS="$(cd "$RAIZ" && bash "$REVISOR" scripts 2>&1)" || rc=$?
case "$PROPIOS" in
  *revisa-secretos.sh:*|*prueba-revisa-secretos.sh:*) falla "el revisor o la prueba se detectan a sí mismos" ;;
  *)                                                   ok "el revisor y la prueba no se detectan a sí mismos" ;;
esac

echo
if [ "$FALLAS" -eq 0 ]; then
  echo "Todas las pruebas pasaron."
  exit 0
fi
echo "Fallaron $FALLAS pruebas."
exit 1
