#!/usr/bin/env bats
# Pruebas de bash/limpieza.sh sobre una carpeta personal falsa (nunca la real).

SCRIPT="$BATS_TEST_DIRNAME/../bash/limpieza.sh"

setup() {
  BIN="$BATS_TEST_TMPDIR/bin"; mkdir -p "$BIN"
  printf '#!/bin/sh\necho Linux\n' > "$BIN/uname"; chmod +x "$BIN/uname"
  export PATH="$BIN:$PATH" NO_COLOR=1
  export HOME="$BATS_TEST_TMPDIR/home" TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$HOME/.cache/app/sub" "$HOME/.local/share/Trash/files" "$TMPDIR"
  echo viejo > "$HOME/.cache/app/sub/viejo.bin";  touch -t 202001010000 "$HOME/.cache/app/sub/viejo.bin"
  echo nuevo > "$HOME/.cache/app/nuevo.bin"
  echo tmp   > "$TMPDIR/viejo.tmp";               touch -t 202001010000 "$TMPDIR/viejo.tmp"
  echo papel > "$HOME/.local/share/Trash/files/doc.txt"
}

@test "sin --aplicar solo simula y no borra nada" {
  run "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"SIMULACIÓN"* ]]
  [ -f "$HOME/.cache/app/sub/viejo.bin" ]
  [ -f "$TMPDIR/viejo.tmp" ]
}

@test "la simulación cuenta solo los archivos antiguos" {
  run "$SCRIPT"
  [[ "$output" =~ Cachés\ de\ aplicaciones.*\ 1\ archivos ]]
}

@test "--aplicar borra lo antiguo y respeta lo reciente" {
  run "$SCRIPT" --aplicar
  [ "$status" -eq 0 ]
  [ ! -e "$HOME/.cache/app/sub/viejo.bin" ]
  [ ! -e "$TMPDIR/viejo.tmp" ]
  [ -f "$HOME/.cache/app/nuevo.bin" ]
  [ ! -d "$HOME/.cache/app/sub" ]   # la carpeta vacía también se va
  [ -d "$HOME/.cache" ]             # la raíz se conserva
}

@test "la papelera solo se toca con --papelera" {
  run "$SCRIPT" --aplicar
  [ -f "$HOME/.local/share/Trash/files/doc.txt" ]
  run "$SCRIPT" --aplicar --papelera
  [ ! -e "$HOME/.local/share/Trash/files/doc.txt" ]
}

@test "--dias decide la antigüedad: archivo modificado hace 72 horas" {
  # Fecha relativa portable (date -v es BSD y date -d es GNU): perl está en ambos.
  perl -e 'utime(time - 3 * 86400, time - 3 * 86400, $ARGV[0])' "$HOME/.cache/app/nuevo.bin"
  run "$SCRIPT" --aplicar            # por defecto, 7 días: se conserva
  [ -f "$HOME/.cache/app/nuevo.bin" ]
  run "$SCRIPT" --aplicar --dias 2   # más de 2 días: se borra
  [ ! -e "$HOME/.cache/app/nuevo.bin" ]
}

@test "con HOME=/ se niega a limpiar" {
  HOME=/ run "$SCRIPT" --aplicar
  [ "$status" -ne 0 ]
  [[ "$output" == *"HOME no es válida"* ]]
}

@test "--dias no numérico devuelve 2" {
  run "$SCRIPT" --dias siete
  [ "$status" -eq 2 ]
}
