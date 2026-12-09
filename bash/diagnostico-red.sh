#!/usr/bin/env bash
# diagnostico-red.sh · Comprueba la conexión paso a paso y dice en qué tramo falla.
#
# Uso: diagnostico-red.sh [--destino IP] [--dominio NOMBRE] [--espera SEGUNDOS]
#   --destino   IP externa para el ping (por defecto 1.1.1.1)
#   --dominio   dominio para probar DNS y HTTPS (por defecto www.wikipedia.org)
#   --espera    segundos máximos por prueba (por defecto 3)
#   --ayuda     muestra esta ayuda
#
# Orden de las pruebas: interfaz y IP → puerta de enlace → Internet por IP → DNS → HTTPS.
# Código de salida: 0 si todo va bien, 1 si alguna prueba falla, 2 si el uso es incorrecto.

set -u

DIR_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/comun.sh
. "$DIR_SCRIPT/lib/comun.sh"

DESTINO="1.1.1.1"
DOMINIO="www.wikipedia.org"
ESPERA=3
FALLOS=0

# Resultado de cada tramo: ok | fallo | aviso | sin_probar
R_IP=sin_probar; R_GW=sin_probar; R_EXT=sin_probar; R_DNS=sin_probar; R_WEB=sin_probar

ayuda() { sed -n '2,11p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

resultado() {
  # resultado <ok|fallo|aviso> <prueba> <detalle>
  local marca
  case "$1" in
    ok)    marca="${C_VERDE}[  OK ]${C_FIN}" ;;
    fallo) marca="${C_ROJO}[FALLO]${C_FIN}"; FALLOS=$((FALLOS + 1)) ;;
    *)     marca="${C_AMARILLO}[AVISO]${C_FIN}" ;;
  esac
  printf '%s %-20s %s\n' "$marca" "$2" "$3"
}

# ---------- Datos de la red, según el sistema ----------
puerta_enlace() {
  if [ "$(detectar_so)" = "macos" ]; then
    route -n get default 2>/dev/null | awk '/gateway:/ {print $2; exit}'
  else
    ip route show default 2>/dev/null | awk '/^default/ {print $3; exit}'
  fi
}

interfaz_salida() {
  if [ "$(detectar_so)" = "macos" ]; then
    route -n get default 2>/dev/null | awk '/interface:/ {print $2; exit}'
  else
    ip route show default 2>/dev/null | awk '/^default/ {for (i = 1; i <= NF; i++) if ($i == "dev") {print $(i + 1); exit}}'
  fi
}

ip_local() {
  local iface="$1"
  if [ "$(detectar_so)" = "macos" ]; then
    ipconfig getifaddr "$iface" 2>/dev/null
  else
    ip -4 -o addr show dev "$iface" 2>/dev/null | awk '{split($4, a, "/"); print a[1]; exit}'
  fi
}

servidores_dns() {
  if [ "$(detectar_so)" = "macos" ]; then
    scutil --dns 2>/dev/null | awk '/nameserver\[[0-9]+\]/ {print $3}' | awk '!visto[$0]++' | head -3 | paste -sd ' ' -
  else
    awk '/^nameserver/ {print $2}' /etc/resolv.conf 2>/dev/null | head -3 | paste -sd ' ' -
  fi
}

hacer_ping() {
  # Un solo paquete con tiempo máximo. macOS usa -t y Linux -W.
  if [ "$(detectar_so)" = "macos" ]; then
    ping -c 1 -t "$ESPERA" "$1" >/dev/null 2>&1
  else
    ping -c 1 -W "$ESPERA" "$1" >/dev/null 2>&1
  fi
}

resolver() {
  if tiene_comando dig; then
    dig +short +time="$ESPERA" +tries=1 "$1" 2>/dev/null | awk '/^[0-9.]+$/ {print; exit}'
  elif tiene_comando nslookup; then
    nslookup "$1" 2>/dev/null | awk '/^Address/ && !/#/ {print $2; exit}'
  elif tiene_comando getent; then
    getent hosts "$1" 2>/dev/null | awk '{print $1; exit}'
  fi
}

# ---------- Pruebas ----------
probar_interfaz() {
  local iface ip
  iface="$(interfaz_salida)"
  if [ -z "$iface" ]; then
    R_IP=fallo; resultado fallo "Interfaz" "No hay ruta por defecto: ¿cable suelto o wifi desconectado?"
    return
  fi
  ip="$(ip_local "$iface")"
  case "$ip" in
    169.254.*) R_IP=fallo; resultado fallo "IP local" "$iface tiene $ip (autoasignada): el router no ha dado IP por DHCP" ;;
    "")        R_IP=fallo; resultado fallo "IP local" "$iface no tiene dirección IPv4" ;;
    *)         R_IP=ok;    resultado ok "IP local" "$iface · $ip" ;;
  esac
}

probar_puerta_enlace() {
  local gw
  gw="$(puerta_enlace)"
  if [ -z "$gw" ]; then
    R_GW=fallo; resultado fallo "Puerta de enlace" "No hay puerta de enlace configurada"
  elif hacer_ping "$gw"; then
    R_GW=ok; resultado ok "Puerta de enlace" "$gw responde"
  else
    # Algunos routers no contestan al ping: no es concluyente por sí solo.
    R_GW=aviso; resultado aviso "Puerta de enlace" "$gw no responde al ping (algunos routers lo bloquean)"
  fi
}

probar_externo() {
  if hacer_ping "$DESTINO"; then
    R_EXT=ok; resultado ok "Internet (IP)" "$DESTINO responde"
  else
    R_EXT=fallo; resultado fallo "Internet (IP)" "$DESTINO no responde"
  fi
}

probar_dns() {
  local ip servidores
  servidores="$(servidores_dns)"
  ip="$(resolver "$DOMINIO")"
  if [ -n "$ip" ]; then
    R_DNS=ok; resultado ok "DNS" "$DOMINIO → $ip (servidores: ${servidores:-?})"
  else
    R_DNS=fallo; resultado fallo "DNS" "No se resuelve $DOMINIO (servidores: ${servidores:-ninguno})"
  fi
}

probar_web() {
  local codigo
  if ! tiene_comando curl; then
    R_WEB=aviso; resultado aviso "HTTPS" "curl no está instalado: prueba omitida"; return
  fi
  codigo="$(curl -sS -o /dev/null -w '%{http_code}' --max-time "$ESPERA" "https://$DOMINIO" 2>/dev/null)"
  case "$codigo" in
    2??|3??) R_WEB=ok; resultado ok "HTTPS" "https://$DOMINIO responde ($codigo)" ;;
    *)       R_WEB=fallo; resultado fallo "HTTPS" "https://$DOMINIO no responde (código ${codigo:-ninguno})" ;;
  esac
}

# ---------- Conclusión ----------
# Se lee de abajo arriba: el primer tramo que falla explica los siguientes.
conclusion() {
  echo
  if [ "$R_IP" = fallo ]; then
    echo "Diagnóstico: el problema está en el propio equipo o en su conexión al router."
    echo "Revisar cable o wifi, renovar la IP (DHCP) y reiniciar el adaptador de red."
  elif [ "$R_EXT" = fallo ] && [ "$R_GW" != ok ]; then
    echo "Diagnóstico: el equipo no llega al router o el router no tiene salida."
    echo "Revisar el router (luces, reinicio) y que el equipo esté en la red correcta."
  elif [ "$R_EXT" = fallo ]; then
    echo "Diagnóstico: hay red local pero no salida a Internet."
    echo "Revisar la línea del proveedor o el cortafuegos del router."
  elif [ "$R_DNS" = fallo ]; then
    echo "Diagnóstico: hay Internet pero falla la resolución de nombres (DNS)."
    echo "Probar otros servidores DNS (p. ej. 1.1.1.1 o 9.9.9.9) o vaciar la caché DNS."
  elif [ "$R_WEB" = fallo ]; then
    echo "Diagnóstico: hay Internet y DNS, pero no carga la web por HTTPS."
    echo "Revisar proxy, cortafuegos, fecha y hora del equipo o el filtrado de contenidos."
  else
    echo "Diagnóstico: la conexión funciona en todos los tramos."
  fi
}

main() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --destino) [ $# -ge 2 ] || morir "Falta el valor de --destino" 2; DESTINO="$2"; shift 2 ;;
      --dominio) [ $# -ge 2 ] || morir "Falta el valor de --dominio" 2; DOMINIO="$2"; shift 2 ;;
      --espera)  [ $# -ge 2 ] || morir "Falta el valor de --espera" 2; ESPERA="$2"; shift 2 ;;
      -h|--ayuda) ayuda; exit 0 ;;
      *) morir "Opción desconocida: $1 (usa --ayuda)" 2 ;;
    esac
  done
  case "$ESPERA" in ''|*[!0-9]*) morir "--espera debe ser un número entero de segundos" 2 ;; esac

  echo "Diagnóstico de red · $(date '+%Y-%m-%d %H:%M')"
  echo
  probar_interfaz
  probar_puerta_enlace
  probar_externo
  probar_dns
  probar_web
  conclusion

  [ "$FALLOS" -eq 0 ]
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
