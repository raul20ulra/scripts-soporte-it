#!/usr/bin/env bats
# Pruebas de bash/diagnostico-red.sh con comandos simulados.
# Se sustituyen uname, ip, ping, dig y curl por versiones falsas en el PATH
# para reproducir cada tipo de avería sin tocar la red real.

SCRIPT="$BATS_TEST_DIRNAME/../bash/diagnostico-red.sh"

setup() {
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"
  # Simula un Linux con una red configurable por variables de entorno.
  printf '#!/bin/sh\necho Linux\n' > "$BIN/uname"
  cat > "$BIN/ip" <<'SIM'
#!/bin/sh
case "$*" in
  "route show default") [ -n "${SIM_GW:-}" ] && echo "default via $SIM_GW dev eth0 proto dhcp" ;;
  *"addr show dev eth0"*) [ -n "${SIM_IP:-}" ] && echo "2: eth0    inet $SIM_IP/24 brd 0.0.0.0 scope global eth0" ;;
esac
SIM
  # ping falla para las IP que aparezcan en SIM_PING_FALLA
  cat > "$BIN/ping" <<'SIM'
#!/bin/sh
for ultimo; do :; done
case " ${SIM_PING_FALLA:-} " in *" $ultimo "*) exit 1 ;; esac
exit 0
SIM
  printf '#!/bin/sh\n[ -n "${SIM_DNS:-}" ] && echo "$SIM_DNS"\nexit 0\n' > "$BIN/dig"
  printf '#!/bin/sh\nprintf "%%s" "${SIM_HTTP:-000}"\n' > "$BIN/curl"
  chmod +x "$BIN"/*
  export PATH="$BIN:$PATH" NO_COLOR=1
  # Red sana por defecto; cada prueba estropea un tramo.
  export SIM_GW=192.168.1.1 SIM_IP=192.168.1.20 SIM_DNS=93.184.215.14 SIM_HTTP=200 SIM_PING_FALLA=""
}

@test "con la red sana todo sale OK y termina con 0" {
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"funciona en todos los tramos"* ]]
  [[ "$output" != *"FALLO"* ]]
}

@test "sin ruta por defecto culpa al equipo o a su conexión" {
  SIM_GW="" run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"No hay ruta por defecto"* ]]
  [[ "$output" == *"en el propio equipo"* ]]
}

@test "una IP 169.254 se detecta como fallo de DHCP" {
  SIM_IP=169.254.10.5 run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"DHCP"* ]]
}

@test "router que no responde y sin Internet apunta al router" {
  SIM_PING_FALLA="192.168.1.1 1.1.1.1" run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no llega al router"* ]]
}

@test "router que responde pero sin Internet apunta al proveedor" {
  SIM_PING_FALLA="1.1.1.1" run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"no salida a Internet"* ]]
}

@test "router que bloquea el ping solo da un aviso si hay Internet" {
  SIM_PING_FALLA="192.168.1.1" run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"AVISO"* ]]
}

@test "fallo de DNS con Internet por IP" {
  SIM_DNS="" run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"resolución de nombres"* ]]
}

@test "fallo solo de HTTPS apunta a proxy o cortafuegos" {
  SIM_HTTP=000 run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"proxy"* ]]
}

@test "--espera no numérico devuelve 2" {
  run "$SCRIPT" --espera abc
  [ "$status" -eq 2 ]
}
