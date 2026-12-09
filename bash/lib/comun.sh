#!/usr/bin/env bash
# Funciones compartidas por los scripts de bash/.
# Se carga con: . "$(dirname "$0")/lib/comun.sh"
# Compatible con Bash 3.2 (macOS): sin arrays asociativos ni mapfile.

# Colores solo si la salida es una terminal y no se ha pedido NO_COLOR.
if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then
  C_ROJO=$'\033[31m'; C_AMARILLO=$'\033[33m'; C_VERDE=$'\033[32m'; C_FIN=$'\033[0m'
else
  C_ROJO=''; C_AMARILLO=''; C_VERDE=''; C_FIN=''
fi

info()  { printf '%s[i]%s %s\n' "$C_VERDE" "$C_FIN" "$*" >&2; }
aviso() { printf '%s[!]%s %s\n' "$C_AMARILLO" "$C_FIN" "$*" >&2; }
error() { printf '%s[x]%s %s\n' "$C_ROJO" "$C_FIN" "$*" >&2; }

# Termina con un mensaje de error y el código indicado (2 = uso incorrecto).
morir() { error "$1"; exit "${2:-1}"; }

tiene_comando() { command -v "$1" >/dev/null 2>&1; }

# macos | linux | otro
detectar_so() {
  case "$(uname -s)" in
    Darwin) echo macos ;;
    Linux)  echo linux ;;
    *)      echo otro ;;
  esac
}

# Convierte bytes a una cifra legible: 1536 -> 1.5 KB
bytes_legibles() {
  awk -v b="${1:-0}" 'BEGIN {
    split("B KB MB GB TB PB", u, " "); i = 1
    while (b >= 1024 && i < 6) { b /= 1024; i++ }
    if (i == 1) printf "%d %s\n", b, u[i]; else printf "%.1f %s\n", b, u[i]
  }'
}

# Convierte segundos a "3 d 4 h 12 min"
segundos_legibles() {
  awk -v s="${1:-0}" 'BEGIN {
    d = int(s / 86400); h = int((s % 86400) / 3600); m = int((s % 3600) / 60)
    out = ""
    if (d > 0) out = out d " d "
    if (h > 0 || d > 0) out = out h " h "
    printf "%s%d min\n", out, m
  }'
}

# Fecha y hora para nombres de archivo: 2026-12-09_1830
marca_tiempo() { date '+%Y-%m-%d_%H%M'; }

# Escribe un texto rellenado con espacios hasta un ancho en CARACTERES (no bytes),
# para que las columnas cuadren con acentos. LC_ALL=C fuerza a cualquier awk
# (BSD, gawk o mawk) a contar bytes; se restan los de continuación UTF-8 (\200-\277).
rellenar() {
  LC_ALL=C awk -v t="$1" -v w="$2" 'BEGIN {
    c = t; extra = gsub(/[\200-\277]/, "", c); n = length(t) - extra
    printf "%s%*s", t, (w > n ? w - n : 0), ""
  }'
}
