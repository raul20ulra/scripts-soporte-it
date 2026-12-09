#!/usr/bin/env bash
# copia-seguridad.sh · Copia comprimida de una carpeta, verificada y con rotación.
#
# Uso: copia-seguridad.sh --origen CARPETA --destino CARPETA [opciones]
#   --origen     carpeta que se copia
#   --destino    carpeta donde se guardan las copias (se crea si no existe)
#   --conservar  cuántas copias de esta carpeta se guardan (por defecto 7)
#   --excluir    patrón que no se copia; se puede repetir (p. ej. --excluir node_modules)
#   --simular    enseña lo que haría sin crear ni borrar nada
#   --ayuda      muestra esta ayuda
#
# Cada copia es <carpeta>_<AAAA-MM-DD_HHMM>.tar.gz con su suma SHA-256 al lado.
# Se comprueba que el archivo se puede leer antes de borrar las copias antiguas.
# Registro en <destino>/copias.log. Para programarla, ver el README (cron o launchd).

set -u

DIR_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comun.sh
. "$DIR_SCRIPT/lib/comun.sh"

ORIGEN=""
DESTINO=""
CONSERVAR=7
SIMULAR=0
EXCLUIR=()

ayuda() { sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

registrar() {
  [ "$SIMULAR" -eq 1 ] && return 0
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$DESTINO/copias.log"
}

suma_sha256() {
  if tiene_comando sha256sum; then sha256sum "$1"; else shasum -a 256 "$1"; fi
}

# Copias existentes de este origen, de la más nueva a la más antigua.
copias_existentes() {
  local base="$1"
  # El nombre lleva la fecha en formato ordenable, así que basta con ordenar al revés.
  find "$DESTINO" -maxdepth 1 -type f -name "${base}_*.tar.gz" 2>/dev/null | sort -r
}

rotar() {
  local base="$1" n=0 copia
  while IFS= read -r copia; do
    [ -n "$copia" ] || continue
    n=$((n + 1))
    [ "$n" -le "$CONSERVAR" ] && continue
    if [ "$SIMULAR" -eq 1 ]; then
      info "Se borraría la copia antigua $(basename "$copia")"
    else
      rm -f "$copia" "$copia.sha256"
      registrar "ROTACIÓN borrada $(basename "$copia")"
      info "Copia antigua borrada: $(basename "$copia")"
    fi
  done <<EOF_COPIAS
$(copias_existentes "$base")
EOF_COPIAS
}

main() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --origen)    [ $# -ge 2 ] || morir "Falta el valor de --origen" 2; ORIGEN="$2"; shift 2 ;;
      --destino)   [ $# -ge 2 ] || morir "Falta el valor de --destino" 2; DESTINO="$2"; shift 2 ;;
      --conservar) [ $# -ge 2 ] || morir "Falta el valor de --conservar" 2; CONSERVAR="$2"; shift 2 ;;
      --excluir)   [ $# -ge 2 ] || morir "Falta el valor de --excluir" 2; EXCLUIR+=("--exclude=$2"); shift 2 ;;
      --simular)   SIMULAR=1; shift ;;
      -h|--ayuda)  ayuda; exit 0 ;;
      *) morir "Opción desconocida: $1 (usa --ayuda)" 2 ;;
    esac
  done
  [ -n "$ORIGEN" ]  || morir "Falta --origen (usa --ayuda)" 2
  [ -n "$DESTINO" ] || morir "Falta --destino (usa --ayuda)" 2
  case "$CONSERVAR" in ''|*[!0-9]*|0) morir "--conservar debe ser un número entero mayor que 0" 2 ;; esac
  [ -d "$ORIGEN" ] || morir "La carpeta de origen no existe: $ORIGEN"

  ORIGEN="$(cd "$ORIGEN" && pwd)"
  local padre base archivo
  padre="$(dirname "$ORIGEN")"
  base="$(basename "$ORIGEN")"

  # El destino no puede estar dentro del origen: la copia se copiaría a sí misma.
  if [ -d "$DESTINO" ]; then
    case "$(cd "$DESTINO" && pwd)/" in "$ORIGEN"/*) morir "El destino no puede estar dentro del origen" 2 ;; esac
  else
    case "$DESTINO" in "$ORIGEN"/*) morir "El destino no puede estar dentro del origen" 2 ;; esac
  fi

  archivo="$DESTINO/${base}_$(marca_tiempo).tar.gz"
  if [ -e "$archivo" ]; then
    # Dos copias en el mismo minuto: se añade un sufijo en vez de sobrescribir.
    archivo="$DESTINO/${base}_$(marca_tiempo)_$$.tar.gz"
  fi

  if [ "$SIMULAR" -eq 1 ]; then
    info "SIMULACIÓN: se copiaría $ORIGEN en $archivo"
    [ ${#EXCLUIR[@]} -gt 0 ] && info "Excluyendo: ${EXCLUIR[*]}"
    rotar "$base"
    return 0
  fi

  mkdir -p "$DESTINO" || morir "No se pudo crear el destino: $DESTINO"
  info "Copiando $ORIGEN …"
  # ${EXCLUIR[@]+...} evita el error de "variable sin definir" de Bash 3.2 con arrays vacíos.
  if ! tar -czf "$archivo" ${EXCLUIR[@]+"${EXCLUIR[@]}"} -C "$padre" "$base" 2>/dev/null; then
    rm -f "$archivo"
    registrar "ERROR al crear la copia de $ORIGEN"
    morir "Falló la creación de la copia"
  fi

  # Verificación: el archivo se puede leer entero.
  if ! tar -tzf "$archivo" >/dev/null 2>&1; then
    registrar "ERROR copia ilegible $(basename "$archivo")"
    morir "La copia no se puede leer: no se borra ninguna copia antigua"
  fi

  (cd "$DESTINO" && suma_sha256 "$(basename "$archivo")" > "$(basename "$archivo").sha256")
  local tam
  tam="$(bytes_legibles "$(wc -c < "$archivo" | tr -d ' ')")"
  registrar "OK $(basename "$archivo") ($tam)"
  info "Copia verificada: $archivo ($tam)"

  rotar "$base"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
