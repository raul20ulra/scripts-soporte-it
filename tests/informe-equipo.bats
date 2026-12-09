#!/usr/bin/env bats
# Pruebas de bash/informe-equipo.sh

SCRIPT="$BATS_TEST_DIRNAME/../bash/informe-equipo.sh"

@test "--ayuda explica el uso y termina bien" {
  run "$SCRIPT" --ayuda
  [ "$status" -eq 0 ]
  [[ "$output" == *"Uso: informe-equipo.sh"* ]]
}

@test "una opción desconocida devuelve el código 2" {
  run "$SCRIPT" --no-existe
  [ "$status" -eq 2 ]
  [[ "$output" == *"Opción desconocida"* ]]
}

@test "un formato no válido devuelve el código 2" {
  run "$SCRIPT" --formato pdf
  [ "$status" -eq 2 ]
}

@test "el informe en texto tiene todas las secciones" {
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  for seccion in General Sistema Hardware Discos; do
    [[ "$output" == *"== $seccion =="* ]]
  done
}

@test "en Markdown sale una tabla por sección" {
  run "$SCRIPT" --formato md
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" == "# Informe del equipo" ]]
  [[ "$output" == *"| Campo | Valor |"* ]]
}

@test "--anonimo oculta el nombre del equipo y el usuario" {
  run "$SCRIPT" --anonimo
  [ "$status" -eq 0 ]
  [[ "$output" != *"$(hostname)"* ]]
  [[ "$output" == *"(oculto)"* ]]
}

@test "--salida guarda el mismo informe en un archivo" {
  destino="$BATS_TEST_TMPDIR/informe.md"
  run "$SCRIPT" --formato md --salida "$destino"
  [ "$status" -eq 0 ]
  [ -s "$destino" ]
  grep -q "## Hardware" "$destino"
}
