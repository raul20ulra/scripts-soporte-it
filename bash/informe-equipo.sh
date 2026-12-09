#!/usr/bin/env bash
# informe-equipo.sh · Informe rápido de un equipo macOS o Linux para un ticket de soporte.
#
# Uso: informe-equipo.sh [--formato texto|md] [--salida ARCHIVO] [--anonimo]
#   --formato   texto (por defecto) o md (Markdown, para pegar en un ticket)
#   --salida    guarda el informe en un archivo además de mostrarlo
#   --anonimo   oculta nombre del equipo, usuario, número de serie e IP
#   --ayuda     muestra esta ayuda
#
# No necesita permisos de administrador ni instala nada. Solo lee información.

set -u

DIR_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comun.sh
. "$DIR_SCRIPT/lib/comun.sh"

FORMATO="texto"
SALIDA=""
ANONIMO=0
DATOS=""   # líneas "Sección|Campo|Valor"

ayuda() { sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

anadir() { DATOS="${DATOS}$1|$2|$3
"; }

# Oculta un valor si se pidió --anonimo.
privado() { if [ "$ANONIMO" -eq 1 ]; then echo "(oculto)"; else echo "${1:-desconocido}"; fi; }

# Traduce el estado de la batería que dan macOS y Linux.
traducir_estado() {
  sed -e 's/discharging/descargando/' -e 's/not charging/sin cargar/' -e 's/charging/cargando/' \
      -e 's/charged/cargada/' -e 's/full/cargada/' -e 's/finishing charge/terminando de cargar/'
}

# ---------- Recogida de datos: macOS ----------
recoger_macos() {
  local version modelo serie cpu nucleos ram_total pagina libres inactivas ram_libre arranque ahora
  version="$(sw_vers -productName 2>/dev/null) $(sw_vers -productVersion 2>/dev/null)"
  modelo="$(sysctl -n hw.model 2>/dev/null)"
  serie="$(ioreg -rd1 -c IOPlatformExpertDevice 2>/dev/null | awk -F'"' '/IOPlatformSerialNumber/ {print $4}')"
  cpu="$(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
  nucleos="$(sysctl -n hw.ncpu 2>/dev/null)"
  ram_total="$(sysctl -n hw.memsize 2>/dev/null)"
  pagina="$(sysctl -n hw.pagesize 2>/dev/null)"
  libres="$(vm_stat 2>/dev/null | awk '/Pages free/ {gsub(/\./, "", $3); print $3}')"
  inactivas="$(vm_stat 2>/dev/null | awk '/Pages inactive/ {gsub(/\./, "", $3); print $3}')"
  ram_libre=$(( (${libres:-0} + ${inactivas:-0}) * ${pagina:-4096} ))
  arranque="$(sysctl -n kern.boottime 2>/dev/null | awk -F'[ ,]+' '{print $4}')"
  ahora="$(date +%s)"

  anadir "Sistema" "Sistema operativo" "$version"
  anadir "Sistema" "Modelo" "${modelo:-desconocido}"
  anadir "Sistema" "Número de serie" "$(privado "$serie")"
  anadir "Sistema" "Encendido desde hace" "$(segundos_legibles $(( ahora - ${arranque:-$ahora} )))"
  anadir "Hardware" "Procesador" "${cpu:-desconocido}"
  anadir "Hardware" "Núcleos" "${nucleos:-?}"
  anadir "Hardware" "Memoria total" "$(bytes_legibles "${ram_total:-0}")"
  anadir "Hardware" "Memoria disponible" "$(bytes_legibles "$ram_libre")"

  local bateria
  bateria="$(pmset -g batt 2>/dev/null | awk -F'; *' 'NR == 2 {sub(/.*\t/, "", $1); print $1 " · " $2}' | traducir_estado)"
  [ -n "$bateria" ] && anadir "Hardware" "Batería" "$bateria"

  local iface ip
  for iface in $(ifconfig -l 2>/dev/null); do
    ip="$(ipconfig getifaddr "$iface" 2>/dev/null)"
    [ -n "$ip" ] && anadir "Red" "$iface" "$(privado "$ip")"
  done
}

# ---------- Recogida de datos: Linux ----------
recoger_linux() {
  local version modelo serie cpu nucleos ram_total ram_libre segundos
  version="desconocido"
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    version="$(. /etc/os-release && echo "${PRETTY_NAME:-$NAME}")"
  fi
  modelo="$(cat /sys/class/dmi/id/product_name 2>/dev/null)"
  serie="$(cat /sys/class/dmi/id/product_serial 2>/dev/null)"
  [ -z "$serie" ] && serie="(requiere sudo)"
  cpu="$(awk -F': ' '/^model name/ {print $2; exit}' /proc/cpuinfo 2>/dev/null)"
  nucleos="$(getconf _NPROCESSORS_ONLN 2>/dev/null)"
  ram_total="$(awk '/^MemTotal:/ {print $2 * 1024}' /proc/meminfo 2>/dev/null)"
  ram_libre="$(awk '/^MemAvailable:/ {print $2 * 1024}' /proc/meminfo 2>/dev/null)"
  segundos="$(awk '{print int($1)}' /proc/uptime 2>/dev/null)"

  anadir "Sistema" "Sistema operativo" "$version"
  anadir "Sistema" "Kernel" "$(uname -r)"
  anadir "Sistema" "Modelo" "${modelo:-desconocido}"
  anadir "Sistema" "Número de serie" "$(privado "$serie")"
  anadir "Sistema" "Encendido desde hace" "$(segundos_legibles "${segundos:-0}")"
  anadir "Hardware" "Procesador" "${cpu:-desconocido}"
  anadir "Hardware" "Núcleos" "${nucleos:-?}"
  anadir "Hardware" "Memoria total" "$(bytes_legibles "${ram_total:-0}")"
  anadir "Hardware" "Memoria disponible" "$(bytes_legibles "${ram_libre:-0}")"

  local bat
  for bat in /sys/class/power_supply/BAT*; do
    [ -r "$bat/capacity" ] || continue
    anadir "Hardware" "Batería" "$(cat "$bat/capacity")% · $(tr '[:upper:]' '[:lower:]' < "$bat/status" 2>/dev/null | traducir_estado)"
  done

  if tiene_comando ip; then
    local linea
    while read -r linea; do
      [ -n "$linea" ] || continue
      anadir "Red" "${linea%% *}" "$(privado "${linea#* }")"
    done <<EOF_IP
$(ip -4 -o addr show 2>/dev/null | awk '$2 != "lo" {split($4, a, "/"); print $2, a[1]}')
EOF_IP
  fi
}

# ---------- Datos comunes ----------
recoger_comun() {
  anadir "General" "Fecha del informe" "$(date '+%Y-%m-%d %H:%M')"
  anadir "General" "Equipo" "$(privado "$(hostname 2>/dev/null)")"
  anadir "General" "Usuario" "$(privado "$(id -un 2>/dev/null)")"
  anadir "General" "Arquitectura" "$(uname -m)"
}

recoger_discos() {
  # df -P da un formato estable en macOS y Linux. Se omiten sistemas virtuales.
  local linea punto
  while read -r linea; do
    [ -n "$linea" ] || continue
    punto="${linea%%|*}"
    # La carpeta personal lleva el nombre del usuario: se muestra como ~
    case "$punto" in "$HOME"/*) punto="~${punto#"$HOME"}" ;; esac
    anadir "Discos" "$punto" "${linea#*|}"
  done <<EOF_DF
$(df -Pk 2>/dev/null | awk 'NR > 1 && $1 !~ /^(devfs|tmpfs|devtmpfs|overlay|map|none|udev)/ && $6 !~ /^\/(System\/Volumes\/(VM|Preboot|Update|xarts|iSCPreboot|Hardware)|dev|run|sys|proc|snap)/ {
  usado = $3 * 1024; total = $2 * 1024
  printf "%s|%s usados de %s (%s)\n", $6, h(usado), h(total), $5
} function h(b,  u, i) { split("B KB MB GB TB", u, " "); i = 1; while (b >= 1024 && i < 5) { b /= 1024; i++ } return sprintf("%.1f %s", b, u[i]) }')
EOF_DF
}

# ---------- Salida ----------
pintar_texto() {
  printf '%s' "$DATOS" | LC_ALL=C awk -F'|' '
    NF < 3 { next }
    $1 != seccion { if (seccion != "") print ""; seccion = $1; print "== " seccion " ==" }
    {
      # Relleno por caracteres, no por bytes: los acentos ocupan 2 bytes en UTF-8
      # y el awk de macOS cuenta bytes. Los bytes de continuación son \200-\277.
      campo = $2 ":"; t = campo; extra = gsub(/[\200-\277]/, "", t)
      ancho = length(campo) - extra; relleno = 24 - ancho; if (relleno < 1) relleno = 1
      printf "  %s%*s%s\n", campo, relleno, "", $3
    }'
}

pintar_md() {
  echo "# Informe del equipo"
  printf '%s' "$DATOS" | awk -F'|' '
    NF < 3 { next }
    $1 != seccion { seccion = $1; print ""; print "## " seccion; print ""; print "| Campo | Valor |"; print "|---|---|" }
    { gsub(/\|/, "/", $3); print "| " $2 " | " $3 " |" }'
}

main() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --formato) [ $# -ge 2 ] || morir "Falta el valor de --formato" 2; FORMATO="$2"; shift 2 ;;
      --salida)  [ $# -ge 2 ] || morir "Falta el valor de --salida" 2; SALIDA="$2"; shift 2 ;;
      --anonimo) ANONIMO=1; shift ;;
      -h|--ayuda) ayuda; exit 0 ;;
      *) morir "Opción desconocida: $1 (usa --ayuda)" 2 ;;
    esac
  done
  case "$FORMATO" in texto|md) ;; *) morir "Formato no válido: $FORMATO (texto o md)" 2 ;; esac

  recoger_comun
  case "$(detectar_so)" in
    macos) recoger_macos ;;
    linux) recoger_linux ;;
    *) aviso "Sistema no reconocido: solo se muestran los datos básicos." ;;
  esac
  recoger_discos

  local informe
  if [ "$FORMATO" = "md" ]; then informe="$(pintar_md)"; else informe="$(pintar_texto)"; fi
  printf '%s\n' "$informe"
  if [ -n "$SALIDA" ]; then
    printf '%s\n' "$informe" > "$SALIDA" || morir "No se pudo escribir en $SALIDA"
    info "Informe guardado en $SALIDA"
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
