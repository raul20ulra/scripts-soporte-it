#!/usr/bin/env bash
# limpieza.sh · Libera espacio borrando cachés y temporales antiguos del usuario.
#
# Uso: limpieza.sh [--aplicar] [--dias N] [--papelera]
#   (sin opciones)  solo SIMULA: enseña qué se borraría y cuánto ocupa
#   --aplicar       borra de verdad
#   --dias N        solo archivos sin modificar en más de N días (por defecto 7)
#   --papelera      incluye la papelera del usuario (se vacía entera)
#   --ayuda         muestra esta ayuda
#
# Solo toca carpetas del propio usuario y nunca necesita sudo.
# macOS: ~/Library/Caches, ~/Library/Logs y $TMPDIR · Linux: ~/.cache y $TMPDIR

set -u

DIR_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comun.sh
. "$DIR_SCRIPT/lib/comun.sh"

APLICAR=0
DIAS=7
PAPELERA=0
TOTAL_KB=0

ayuda() { sed -n '2,13p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# Carpetas candidatas según el sistema. Una por línea: "etiqueta|ruta|modo"
# modo "antiguos" = archivos con más de N días · modo "todo" = todo el contenido
objetivos() {
  local tmp="${TMPDIR:-/tmp}"
  tmp="${tmp%/}"
  if [ "$(detectar_so)" = "macos" ]; then
    echo "Cachés de aplicaciones|$HOME/Library/Caches|antiguos"
    echo "Registros (logs)|$HOME/Library/Logs|antiguos"
    [ "$PAPELERA" -eq 1 ] && echo "Papelera|$HOME/.Trash|todo"
  else
    echo "Cachés de aplicaciones|$HOME/.cache|antiguos"
    [ "$PAPELERA" -eq 1 ] && echo "Papelera|$HOME/.local/share/Trash|todo"
  fi
  echo "Temporales|$tmp|antiguos"
}

# Lista (separada por NUL) los archivos a borrar de una carpeta.
buscar() {
  local ruta="$1" modo="$2"
  if [ "$modo" = "todo" ]; then
    find "$ruta" -mindepth 1 -type f -print0 2>/dev/null
  else
    find "$ruta" -mindepth 1 -type f -user "$(id -un)" -mtime +"$DIAS" -print0 2>/dev/null
  fi
}

tamano_kb() {
  buscar "$1" "$2" | xargs -0 du -k 2>/dev/null | awk '{s += $1} END {print s + 0}'
}

contar() {
  buscar "$1" "$2" | tr -cd '\0' | wc -c | tr -d ' '
}

borrar() {
  local ruta="$1" modo="$2"
  buscar "$ruta" "$modo" | xargs -0 rm -f 2>/dev/null
  # Carpetas que hayan quedado vacías (sin borrar la carpeta raíz).
  find "$ruta" -mindepth 1 -type d -empty -delete 2>/dev/null
  return 0
}

main() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --aplicar)  APLICAR=1; shift ;;
      --papelera) PAPELERA=1; shift ;;
      --dias) [ $# -ge 2 ] || morir "Falta el valor de --dias" 2; DIAS="$2"; shift 2 ;;
      -h|--ayuda) ayuda; exit 0 ;;
      *) morir "Opción desconocida: $1 (usa --ayuda)" 2 ;;
    esac
  done
  case "$DIAS" in ''|*[!0-9]*) morir "--dias debe ser un número entero" 2 ;; esac

  # Salvaguarda: sin HOME válido no se toca nada.
  case "${HOME:-}" in ""|/) morir "La variable HOME no es válida: no se limpia nada" ;; esac

  if [ "$APLICAR" -eq 1 ]; then
    echo "Limpieza (se borran archivos con más de $DIAS días)"
  else
    echo "SIMULACIÓN: no se borra nada. Usa --aplicar para limpiar de verdad."
  fi
  echo

  local linea etiqueta ruta modo kb n
  while IFS= read -r linea; do
    etiqueta="${linea%%|*}"; linea="${linea#*|}"
    ruta="${linea%%|*}";     modo="${linea#*|}"
    if [ ! -d "$ruta" ]; then
      printf '  %s %s\n' "$(rellenar "$etiqueta" 24)" "(no existe)"
      continue
    fi
    kb="$(tamano_kb "$ruta" "$modo")"
    n="$(contar "$ruta" "$modo")"
    TOTAL_KB=$((TOTAL_KB + kb))
    printf '  %s %10s  %6s archivos\n' "$(rellenar "$etiqueta" 24)" "$(bytes_legibles $((kb * 1024)))" "$n"
    [ "$APLICAR" -eq 1 ] && [ "$n" -gt 0 ] && borrar "$ruta" "$modo"
  done <<EOF_OBJ
$(objetivos)
EOF_OBJ

  echo
  if [ "$APLICAR" -eq 1 ]; then
    echo "Espacio liberado: $(bytes_legibles $((TOTAL_KB * 1024)))"
  else
    echo "Se podrían liberar: $(bytes_legibles $((TOTAL_KB * 1024)))"
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
