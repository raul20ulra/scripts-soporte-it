# Scripts de soporte IT

[![Pruebas](https://github.com/raul20ulra/scripts-soporte-it/actions/workflows/ci.yml/badge.svg)](https://github.com/raul20ulra/scripts-soporte-it/actions/workflows/ci.yml)

Scripts para las tareas de soporte técnico que más se repiten: sacar el informe de un equipo, encontrar dónde falla la red, liberar espacio, hacer copias de seguridad y dar de alta usuarios en lote.

- **Bash** para macOS y Linux (compatible con el Bash 3.2 que trae macOS).
- **PowerShell** para Windows (PowerShell 5.1 y 7).
- **Seguro por defecto:** lo que borra archivos del usuario solo simula hasta que se le pide `--aplicar`, y el alta de usuarios admite `-WhatIf`.
- **Probado:** 36 pruebas con [bats](https://github.com/bats-core/bats-core) y 33 con [Pester](https://pester.dev), más análisis estático con shellcheck y PSScriptAnalyzer. Se ejecutan solas en Linux, macOS y Windows con GitHub Actions.

## Scripts

| Tarea | macOS / Linux | Windows |
|---|---|---|
| Informe del equipo para un ticket | [`bash/informe-equipo.sh`](bash/informe-equipo.sh) | [`powershell/Informe-Equipo.ps1`](powershell/Informe-Equipo.ps1) |
| Diagnóstico de red por tramos | [`bash/diagnostico-red.sh`](bash/diagnostico-red.sh) | [`powershell/Diagnostico-Red.ps1`](powershell/Diagnostico-Red.ps1) |
| Limpieza de cachés y temporales | [`bash/limpieza.sh`](bash/limpieza.sh) | — |
| Copias de seguridad con rotación | [`bash/copia-seguridad.sh`](bash/copia-seguridad.sh) | — |
| Alta de usuarios en lote desde CSV | — | [`powershell/Nuevos-Usuarios.ps1`](powershell/Nuevos-Usuarios.ps1) |

Todos los scripts tienen ayuda: `--ayuda` en Bash y `Get-Help .\Script.ps1 -Full` en PowerShell.

### Informe del equipo

Sistema operativo, modelo, número de serie, tiempo encendido, procesador, memoria, batería, discos e IP, sin permisos de administrador. Con `--formato md` sale en Markdown para pegarlo en el ticket, y con `--anonimo` oculta el nombre del equipo, el usuario, el número de serie y las IP.

```bash
./bash/informe-equipo.sh --formato md --anonimo --salida informe.md
```

```powershell
.\powershell\Informe-Equipo.ps1 -Formato Markdown -Anonimo -Salida informe.md
```

Ejemplo de salida: [`docs/ejemplos-salida/informe-equipo-macos.md`](docs/ejemplos-salida/informe-equipo-macos.md)

### Diagnóstico de red

Prueba la conexión en orden (IP local y DHCP → puerta de enlace → Internet por IP → DNS → HTTPS) y, según el primer tramo que falla, dice dónde está el problema: el equipo, el router, el proveedor, el DNS o un proxy o cortafuegos.

```text
[  OK ] IP local             en0 · 192.168.1.20
[  OK ] Puerta de enlace     192.168.1.1 responde
[  OK ] Internet (IP)        1.1.1.1 responde
[  OK ] DNS                  example.com → 104.20.23.154 (servidores: 192.168.1.1)
[FALLO] HTTPS                https://example.com no responde (código 000)

Diagnóstico: hay Internet y DNS, pero no carga la web por HTTPS.
Revisar proxy, cortafuegos, fecha y hora del equipo o el filtrado de contenidos.
```

Este ejemplo es real: en esa red el dominio estaba filtrado por HTTPS. Más en [`docs/ejemplos-salida/diagnostico-red.txt`](docs/ejemplos-salida/diagnostico-red.txt).
Devuelve `0` si todo va bien y `1` si algo falla, así que se puede usar desde otros scripts o desde una herramienta de monitorización.

### Limpieza

Solo toca carpetas del propio usuario (cachés, registros y temporales) y solo archivos con más de 7 días (`--dias N`). Sin `--aplicar` no borra nada: enseña qué se borraría y cuánto ocupa. La papelera solo se vacía con `--papelera`.

```bash
./bash/limpieza.sh              # simulación
./bash/limpieza.sh --aplicar    # limpieza real
```

### Copias de seguridad

Crea `<carpeta>_<fecha>.tar.gz`, comprueba que se puede leer, guarda su suma SHA-256 y solo entonces borra las copias que sobran (`--conservar N`, 7 por defecto). Deja un registro en `copias.log`.

```bash
./bash/copia-seguridad.sh --origen ~/Documentos --destino /Volumes/Copias --conservar 14 --excluir node_modules
```

Para que se haga sola cada día a las 21:00, con `crontab -e`:

```cron
0 21 * * * /ruta/scripts-soporte-it/bash/copia-seguridad.sh --origen "$HOME/Documentos" --destino /Volumes/Copias >/dev/null 2>&1
```

Para comprobar o restaurar una copia:

```bash
shasum -a 256 -c documentos_2026-12-09_2100.tar.gz.sha256   # en Linux: sha256sum -c
tar -xzf documentos_2026-12-09_2100.tar.gz -C /ruta/donde/restaurar
```

### Alta de usuarios en lote (Windows)

Lee un CSV con `Nombre, Apellido, Departamento, Grupo` ([ejemplo con datos ficticios](powershell/ejemplos/usuarios.csv)) y para cada persona:

- genera un nombre de usuario sin acentos ni eñes (`José Ángel Núñez` → `jose.nunez`), de 20 caracteres como máximo y sin repetir (`lucia.martin`, `lucia.martin2`);
- crea una contraseña temporal aleatoria (generador criptográfico, sin caracteres que se confundan al dictarla) y obliga a cambiarla en el primer inicio de sesión;
- añade la cuenta a su grupo local.

```powershell
.\powershell\Nuevos-Usuarios.ps1 -Csv .\powershell\ejemplos\usuarios.csv -WhatIf   # simulación
.\powershell\Nuevos-Usuarios.ps1 -Csv .\usuarios.csv -ExportarCredenciales .\claves.csv
```

Necesita una consola de administrador. Las contraseñas solo se guardan si se pide `-ExportarCredenciales`: ese archivo hay que entregarlo por un canal seguro y borrarlo después.

## Pruebas

```bash
brew install shellcheck bats-core     # o: sudo apt install shellcheck bats
shellcheck -x bash/*.sh bash/lib/*.sh
bats tests/
```

```powershell
Install-Module Pester -MinimumVersion 5.5 -Scope CurrentUser
Install-Module PSScriptAnalyzer -Scope CurrentUser
Invoke-ScriptAnalyzer -Path ./powershell -Recurse -Settings ./PSScriptAnalyzerSettings.psd1
Invoke-Pester ./tests/powershell
```

Las pruebas no tocan el equipo real: la red se simula sustituyendo `ping`, `ip`, `dig` y `curl` por versiones falsas, la limpieza trabaja sobre una carpeta personal falsa y en PowerShell se simulan los cmdlets de CIM y de red con `Mock`.

## Estructura

```text
bash/               scripts para macOS y Linux
  lib/comun.sh      funciones compartidas (mensajes, tamaños, alineación con acentos)
powershell/         scripts para Windows
  ejemplos/         CSV de ejemplo con datos ficticios
tests/              pruebas bats
  powershell/       pruebas Pester
docs/ejemplos-salida/
```

## Licencia

MIT © Raúl Sánchez
