#!/usr/bin/env bats
# Pruebas de bash/copia-seguridad.sh en carpetas temporales.

SCRIPT="$BATS_TEST_DIRNAME/../bash/copia-seguridad.sh"

setup() {
  export NO_COLOR=1
  ORIG="$BATS_TEST_TMPDIR/documentos"; DEST="$BATS_TEST_TMPDIR/copias"
  mkdir -p "$ORIG/facturas" "$ORIG/node_modules/paquete"
  echo "factura 001 (ficticia)" > "$ORIG/facturas/f001.txt"
  echo "dependencia" > "$ORIG/node_modules/paquete/index.js"
}

copias() { find "$DEST" -name 'documentos_*.tar.gz' | sort; }

@test "crea una copia comprimida, legible y con su SHA-256" {
  run "$SCRIPT" --origen "$ORIG" --destino "$DEST"
  [ "$status" -eq 0 ]
  archivo="$(copias | head -1)"
  [ -f "$archivo" ] && [ -f "$archivo.sha256" ]
  tar -tzf "$archivo" | grep -q 'documentos/facturas/f001.txt'
  (cd "$DEST" && { sha256sum -c "$(basename "$archivo").sha256" 2>/dev/null || shasum -a 256 -c "$(basename "$archivo").sha256"; })
}

@test "--excluir deja fuera lo indicado" {
  run "$SCRIPT" --origen "$ORIG" --destino "$DEST" --excluir node_modules
  [ "$status" -eq 0 ]
  ! tar -tzf "$(copias | head -1)" | grep -q node_modules
}

@test "deja constancia en copias.log" {
  "$SCRIPT" --origen "$ORIG" --destino "$DEST"
  grep -q ' OK documentos_' "$DEST/copias.log"
}

@test "la rotación conserva solo las N copias más recientes" {
  mkdir -p "$DEST"
  for d in 01 02 03 04; do touch "$DEST/documentos_2026-01-${d}_1200.tar.gz"; done
  run "$SCRIPT" --origen "$ORIG" --destino "$DEST" --conservar 2
  [ "$status" -eq 0 ]
  [ "$(copias | wc -l | tr -d ' ')" -eq 2 ]
  [ -f "$DEST/documentos_2026-01-04_1200.tar.gz" ]   # la más reciente de las antiguas
  [ ! -e "$DEST/documentos_2026-01-01_1200.tar.gz" ]
}

@test "la rotación no toca copias de otras carpetas" {
  mkdir -p "$DEST"
  touch "$DEST/otra_2026-01-01_1200.tar.gz"
  "$SCRIPT" --origen "$ORIG" --destino "$DEST" --conservar 1
  [ -f "$DEST/otra_2026-01-01_1200.tar.gz" ]
}

@test "--simular no crea ni borra nada" {
  mkdir -p "$DEST"
  for d in 01 02 03; do touch "$DEST/documentos_2026-01-${d}_1200.tar.gz"; done
  run "$SCRIPT" --origen "$ORIG" --destino "$DEST" --conservar 1 --simular
  [ "$status" -eq 0 ]
  [[ "$output" == *"Se borraría"* ]]
  [ "$(copias | wc -l | tr -d ' ')" -eq 3 ]
  [ ! -e "$DEST/copias.log" ]
}

@test "dos copias en el mismo minuto no se pisan" {
  "$SCRIPT" --origen "$ORIG" --destino "$DEST"
  "$SCRIPT" --origen "$ORIG" --destino "$DEST"
  [ "$(copias | wc -l | tr -d ' ')" -eq 2 ]
}

@test "rechaza un destino dentro del origen" {
  run "$SCRIPT" --origen "$ORIG" --destino "$ORIG/copias"
  [ "$status" -eq 2 ]
  [[ "$output" == *"dentro del origen"* ]]
}

@test "errores de uso: falta origen, origen inexistente, --conservar 0" {
  run "$SCRIPT" --destino "$DEST";                      [ "$status" -eq 2 ]
  run "$SCRIPT" --origen /no/existe --destino "$DEST";  [ "$status" -eq 1 ]
  run "$SCRIPT" --origen "$ORIG" --destino "$DEST" --conservar 0; [ "$status" -eq 2 ]
}
