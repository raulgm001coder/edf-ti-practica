#!/usr/bin/env bash
# revisa-secretos.sh - Busca posibles secretos expuestos en una carpeta.
# Imprime tipo, ruta y línea de cada hallazgo. NUNCA imprime el valor.
#
# Uso:    ./scripts/revisa-secretos.sh [carpeta]     (por omisión: la carpeta actual)
# Salida: 0 sin hallazgos, 1 con hallazgos,
#         2 uso incorrecto, carpeta inexistente o archivos que no se pudieron leer.
#
# Solo usa bash, grep y find (vienen en macOS, Linux y Git Bash). Compatible con
# bash 3.2: sin arreglos asociativos, sin mapfile, sin grep -P, sin \s ni \b.
set -euo pipefail

# Locale C: grep no confunde un archivo con acentos en Latin-1 con un binario.
export LC_ALL=C
# Que ninguna configuración de grep del usuario (color, opciones) cambie la salida.
unset GREP_OPTIONS GREP_COLOR GREP_COLORS

if [ "$#" -gt 1 ]; then
  echo "Uso: $0 [carpeta]" >&2
  exit 2
fi
DIR="${1:-.}"
if [ ! -d "$DIR" ]; then
  echo "Error: la carpeta '$DIR' no existe." >&2
  exit 2
fi
# Quitar diagonales finales para que las rutas no salgan como dir//archivo
while [ "$DIR" != "/" ] && [ "${DIR%/}" != "$DIR" ]; do DIR="${DIR%/}"; done

# --- Patrones (expresiones regulares extendidas) ---------------------------
# Están escritos para que este archivo no se detecte a sí mismo: los guiones de
# la cabecera de una llave van como -{5} y ninguna variable lleva en su nombre
# las palabras que se buscan.

# Llave privada: PEM (RSA, EC, DSA, OPENSSH, ENCRYPTED, PGP) y PuTTY.
PATRON_LLAVE='-{5}BEGIN ([A-Z0-9]+ )*PRIVATE KEY( BLOCK)?-{5}|PuTTY-User-Key-File-[0-9]'

# Formatos de proveedor: AWS, GitHub, Slack, Stripe, Google, Anthropic/OpenAI,
# JWT y el prefijo edfprac_ de esta práctica.
PATRON_PROVEEDOR='(AKIA|ASIA)[0-9A-Z]{16}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|xox[abprs]-[A-Za-z0-9-]{10,}|[sr]k_live_[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_-]{35}|sk-(ant|proj)-[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}[.]eyJ[A-Za-z0-9_-]{10,}[.][A-Za-z0-9_-]{10,}|edfprac_[A-Za-z0-9]{20,}'

# Credenciales dentro de una URL: esquema://usuario:<clave>@servidor
PATRON_URL="[A-Za-z][A-Za-z0-9+.-]*://[^/[:space:]:@\"']+:[^/[:space:]@\"'\$<{%][^/[:space:]@\"']*@"

# Asignación "nombre = valor" donde el nombre delata el tipo de dato.
NOMBRES_A='password|passwd|contrase(ñ|n)a'
NOMBRES_B='token|secret|api[_-]?key|access[_-]?key|private[_-]?key'
NOMBRE='[A-Za-z0-9_.-]*'
OPERADOR="[\"']?[[:space:]]*(=|:|=>)[[:space:]]*"
# El valor no puede empezar con $ < { % ? * ( = ni comilla invertida:
# así se descartan referencias a variables (${X}, $X) y plantillas (<...>, {{x}}).
PRIMERO="[^[:space:]\"'\`\$<{%?*(=]"
RESTO="[^[:space:]\"']"
VALOR_LIBRE="[\"']?${PRIMERO}${RESTO}{7,}"           # configuración: con o sin comillas
VALOR_COMILLAS="[\"']${PRIMERO}${RESTO}{7,}[\"']"    # código: solo literal entre comillas

asignacion() { printf '%s(%s)%s%s%s' "$NOMBRE" "$1" "$NOMBRE" "$OPERADOR" "$2"; }
PATRON_A_CONF="$(asignacion "$NOMBRES_A" "$VALOR_LIBRE")"
PATRON_A_CODIGO="$(asignacion "$NOMBRES_A" "$VALOR_COMILLAS")"
PATRON_B_CONF="$(asignacion "$NOMBRES_B" "$VALOR_LIBRE")"
PATRON_B_CODIGO="$(asignacion "$NOMBRES_B" "$VALOR_COMILLAS")"

# Marcadores de ejemplo que no son secretos (cambiame, changeme, xxxx, <valor>...).
# Se aplica a la salida de "grep -n": el ^[0-9]+: salta el número de línea.
MARCADOR="(=|:)[[:space:]]*[\"']?(cambia|change|x{4}|[*]{3}|<|tu[_-]|your[_-]|ejemplo|example|sample|placeholder|dummy|redacted|password|passwd|contrase|secret|token)"

# --- Estado ----------------------------------------------------------------
N_ENV=0; N_LLAVE=0; N_PROVEEDOR=0; N_URL=0; N_A=0; N_B=0; TOTAL=0
LECTURA_INCOMPLETA=0
SEP=$'\037'          # separador para recordar qué ruta:línea ya se reportó
VISTOS="$SEP"

# Archivos de configuración: ahí un valor sin comillas también cuenta.
es_config() {
  case "${1##*/}" in
    .env|.env.*|*.env|.envrc|*.conf|*.cfg|*.ini|*.properties|*.yml|*.yaml|*.toml|*.log) return 0 ;;
  esac
  return 1
}

contar() {
  case "$1" in
    archivo-env)        N_ENV=$((N_ENV + 1)) ;;
    llave-privada)      N_LLAVE=$((N_LLAVE + 1)) ;;
    token-conocido)     N_PROVEEDOR=$((N_PROVEEDOR + 1)) ;;
    url-con-credencial) N_URL=$((N_URL + 1)) ;;
    contrasena)         N_A=$((N_A + 1)) ;;
    secreto-generico)   N_B=$((N_B + 1)) ;;
  esac
  TOTAL=$((TOTAL + 1))
}

# Imprime un hallazgo. Recibe tipo, ruta y número de línea: nunca el contenido.
# Una misma ruta:línea se reporta una sola vez, con el primer tipo que la encontró.
reportar() {
  local tipo="$1" ruta="$2" linea="$3" clave
  clave="$SEP$ruta$SEP$linea$SEP"
  case "$VISTOS" in *"$clave"*) return 0 ;; esac
  VISTOS="$VISTOS$ruta$SEP$linea$SEP"
  printf '%-19s %s:%s\n' "$tipo" "${ruta#./}" "$linea"
  contar "$tipo"
}

# Números de línea de un archivo que coinciden con un patrón.
# El contenido de la línea solo pasa por "read" y se descarta: no se imprime.
#   $1 patrón  $2 archivo  $3 "i" = sin distinguir mayúsculas
#   $4 filtro: "marcador" (quita valores de ejemplo), "aws" (quita claves EXAMPLE) o "-"
lineas() {
  local patron="$1" archivo="$2" opciones="-nE" n resto
  if [ "$3" = i ]; then opciones="-niE"; fi
  case "$4" in
    marcador) grep $opciones -e "$patron" -- "$archivo" | grep -viE -e "^[0-9]+:.*$MARCADOR" || true ;;
    aws)      grep $opciones -e "$patron" -- "$archivo" | grep -v -e 'EXAMPLE' || true ;;
    *)        grep $opciones -e "$patron" -- "$archivo" || true ;;
  esac | while IFS=: read -r n resto; do echo "$n"; done
}

# Revisa un tipo de hallazgo en toda la carpeta.
#   $1 tipo  $2 patrón para configuración  $3 patrón para código
#   $4 "i" o "-"  $5 filtro (ver lineas)
# Primero grep -l (solo rutas, separadas por \0); luego grep -n en cada archivo.
# Al final de la lista viene un registro vacío y después el código de salida de grep.
revisar() {
  local tipo="$1" p_conf="$2" p_codigo="$3" mayus="$4" filtro="$5"
  local opciones="-rlIE" archivo rc patron n
  if [ "$mayus" = i ]; then opciones="-rlIiE"; fi
  while IFS= read -r -d '' archivo; do
    if [ -z "$archivo" ]; then
      IFS= read -r -d '' rc
      [ "$rc" -le 1 ] || LECTURA_INCOMPLETA=1
      continue
    fi
    patron="$p_codigo"
    if es_config "$archivo"; then patron="$p_conf"; fi
    for n in $(lineas "$patron" "$archivo" "$mayus" "$filtro"); do
      reportar "$tipo" "$archivo" "$n"
    done
  done < <(rc=0
           grep $opciones --null --exclude-dir=.git --exclude-dir=node_modules \
             -e "$p_conf" -- "$DIR" || rc=$?
           printf '\0%s\0' "$rc")
}

# Archivos .env por nombre (no las plantillas). Se reportan completos, con línea "-".
revisar_archivos_env() {
  local archivo rc
  while IFS= read -r -d '' archivo; do
    if [ -z "$archivo" ]; then
      IFS= read -r -d '' rc
      [ "$rc" -eq 0 ] || LECTURA_INCOMPLETA=1
      continue
    fi
    case "${archivo##*/}" in
      *.example|*.sample|*.template|*.dist|*.ejemplo|*.plantilla) continue ;;
    esac
    reportar archivo-env "$archivo" -
  done < <(rc=0
           find "$DIR" \( -name .git -o -name node_modules \) -prune -o -type f \
             \( -name .env -o -name '.env.*' -o -name '*.env' -o -name .envrc \) -print0 || rc=$?
           printf '\0%s\0' "$rc")
}

# --- Revisión, de lo más específico a lo más genérico ----------------------
revisar_archivos_env
revisar llave-privada      "$PATRON_LLAVE"     "$PATRON_LLAVE"     - -
revisar token-conocido     "$PATRON_PROVEEDOR" "$PATRON_PROVEEDOR" - aws
revisar url-con-credencial "$PATRON_URL"       "$PATRON_URL"       i marcador
revisar contrasena         "$PATRON_A_CONF"    "$PATRON_A_CODIGO"  i marcador
revisar secreto-generico   "$PATRON_B_CONF"    "$PATRON_B_CODIGO"  i marcador

if [ "$TOTAL" -eq 0 ]; then echo "Sin hallazgos."; fi
echo
echo "Resumen"
printf '  %-20s %d\n' archivo-env        "$N_ENV"
printf '  %-20s %d\n' llave-privada      "$N_LLAVE"
printf '  %-20s %d\n' token-conocido     "$N_PROVEEDOR"
printf '  %-20s %d\n' url-con-credencial "$N_URL"
printf '  %-20s %d\n' contrasena         "$N_A"
printf '  %-20s %d\n' secreto-generico   "$N_B"
printf '  %-20s %d\n' Total              "$TOTAL"

if [ "$LECTURA_INCOMPLETA" -eq 1 ]; then
  echo "Aviso: hubo archivos o carpetas que no se pudieron leer; la revisión está incompleta." >&2
fi
if [ "$TOTAL" -gt 0 ]; then exit 1; fi
if [ "$LECTURA_INCOMPLETA" -eq 1 ]; then exit 2; fi
exit 0
