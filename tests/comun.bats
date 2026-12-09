#!/usr/bin/env bats
# Pruebas de las funciones compartidas de bash/lib/comun.sh

setup() { . "$BATS_TEST_DIRNAME/../bash/lib/comun.sh"; }

@test "bytes_legibles: bytes, KB y GB" {
  [ "$(bytes_legibles 512)" = "512 B" ]
  [ "$(bytes_legibles 1536)" = "1.5 KB" ]
  [ "$(bytes_legibles 17179869184)" = "16.0 GB" ]
}

@test "segundos_legibles: pasa segundos a d, h y min" {
  [ "$(segundos_legibles 120)" = "2 min" ]
  [ "$(segundos_legibles 3660)" = "1 h 1 min" ]
  [ "$(segundos_legibles 90000)" = "1 d 1 h 0 min" ]
}

@test "detectar_so devuelve un valor conocido" {
  run detectar_so
  [[ "$output" =~ ^(macos|linux|otro)$ ]]
}

@test "tiene_comando distingue lo que existe de lo que no" {
  tiene_comando sh
  ! tiene_comando comando-que-no-existe-123
}
