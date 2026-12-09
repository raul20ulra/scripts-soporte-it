<#
.SYNOPSIS
    Informe rápido de un equipo Windows para un ticket de soporte.

.DESCRIPTION
    Recoge sistema, hardware, batería, discos y red con CIM (sin permisos de
    administrador) y lo muestra en texto o en Markdown para pegarlo en un ticket.

.PARAMETER Formato
    Texto (por defecto) o Markdown.

.PARAMETER Salida
    Ruta de un archivo donde guardar también el informe.

.PARAMETER Anonimo
    Oculta nombre del equipo, usuario, número de serie e IP.

.EXAMPLE
    .\Informe-Equipo.ps1 -Formato Markdown -Anonimo -Salida informe.md
#>
[CmdletBinding()]
param(
    [ValidateSet('Texto', 'Markdown')]
    [string]$Formato = 'Texto',

    [string]$Salida,

    [switch]$Anonimo
)

Set-StrictMode -Version Latest

function Format-Bytes {
    param([double]$Bytes)
    $unidades = 'B', 'KB', 'MB', 'GB', 'TB'
    $i = 0
    while ($Bytes -ge 1024 -and $i -lt $unidades.Count - 1) { $Bytes /= 1024; $i++ }
    if ($i -eq 0) { return '{0} B' -f [int]$Bytes }
    return ('{0:N1} {1}' -f $Bytes, $unidades[$i]).Replace(',', '.')
}

function Format-Duracion {
    param([timespan]$Tiempo)
    $partes = @()
    if ($Tiempo.Days -gt 0) { $partes += '{0} d' -f $Tiempo.Days }
    if ($Tiempo.Days -gt 0 -or $Tiempo.Hours -gt 0) { $partes += '{0} h' -f $Tiempo.Hours }
    $partes += '{0} min' -f $Tiempo.Minutes
    return $partes -join ' '
}

function Get-ValorPrivado {
    param($Valor, [switch]$Ocultar)
    if ($Ocultar) { return '(oculto)' }
    if ([string]::IsNullOrWhiteSpace("$Valor")) { return 'desconocido' }
    return "$Valor".Trim()
}

function Get-DatosEquipo {
    <# Devuelve una lista de objetos Seccion/Campo/Valor. #>
    param([switch]$Anonimo)

    $datos = [System.Collections.Generic.List[object]]::new()
    function Add-Dato($Seccion, $Campo, $Valor) {
        $datos.Add([pscustomobject]@{ Seccion = $Seccion; Campo = $Campo; Valor = "$Valor" })
    }

    $so = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1

    Add-Dato 'General' 'Fecha del informe' (Get-Date -Format 'yyyy-MM-dd HH:mm')
    Add-Dato 'General' 'Equipo' (Get-ValorPrivado $env:COMPUTERNAME -Ocultar:$Anonimo)
    Add-Dato 'General' 'Usuario' (Get-ValorPrivado $env:USERNAME -Ocultar:$Anonimo)
    Add-Dato 'General' 'Arquitectura' $so.OSArchitecture

    Add-Dato 'Sistema' 'Sistema operativo' ('{0} ({1})' -f $so.Caption, $so.Version)
    Add-Dato 'Sistema' 'Fabricante y modelo' ('{0} {1}' -f $cs.Manufacturer, $cs.Model)
    Add-Dato 'Sistema' 'Número de serie' (Get-ValorPrivado $bios.SerialNumber -Ocultar:$Anonimo)
    Add-Dato 'Sistema' 'Encendido desde hace' (Format-Duracion ((Get-Date) - $so.LastBootUpTime))

    Add-Dato 'Hardware' 'Procesador' $cpu.Name.Trim()
    Add-Dato 'Hardware' 'Núcleos' ('{0} físicos / {1} lógicos' -f $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
    Add-Dato 'Hardware' 'Memoria total' (Format-Bytes $cs.TotalPhysicalMemory)
    Add-Dato 'Hardware' 'Memoria disponible' (Format-Bytes ($so.FreePhysicalMemory * 1KB))

    $bateria = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($bateria) {
        # BatteryStatus 2 = conectado a la corriente; el resto, con batería.
        $estado = if ($bateria.BatteryStatus -eq 2) { 'conectado' } else { 'con batería' }
        Add-Dato 'Hardware' 'Batería' ('{0}% · {1}' -f $bateria.EstimatedChargeRemaining, $estado)
    }

    # DriveType 3 = disco local
    foreach ($disco in Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3') {
        if (-not $disco.Size) { continue }
        $usado = $disco.Size - $disco.FreeSpace
        Add-Dato 'Discos' $disco.DeviceID ('{0} usados de {1} ({2:N0}%)' -f (Format-Bytes $usado), (Format-Bytes $disco.Size), (100 * $usado / $disco.Size))
    }

    $redes = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=True'
    foreach ($red in $redes) {
        $ipv4 = $red.IPAddress | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -First 1
        if ($ipv4) { Add-Dato 'Red' $red.Description (Get-ValorPrivado $ipv4 -Ocultar:$Anonimo) }
    }

    return $datos
}

function ConvertTo-InformeTexto {
    param([object[]]$Datos)
    $lineas = @()
    $seccion = $null
    foreach ($d in $Datos) {
        if ($d.Seccion -ne $seccion) {
            if ($null -ne $seccion) { $lineas += '' }
            $seccion = $d.Seccion
            $lineas += "== $seccion =="
        }
        $lineas += '  {0,-24}{1}' -f "$($d.Campo):", $d.Valor
    }
    return $lineas -join [Environment]::NewLine
}

function ConvertTo-InformeMarkdown {
    param([object[]]$Datos)
    $lineas = @('# Informe del equipo')
    $seccion = $null
    foreach ($d in $Datos) {
        if ($d.Seccion -ne $seccion) {
            $seccion = $d.Seccion
            $lineas += '', "## $seccion", '', '| Campo | Valor |', '|---|---|'
        }
        $lineas += '| {0} | {1} |' -f $d.Campo, ($d.Valor -replace '\|', '/')
    }
    return $lineas -join [Environment]::NewLine
}

# Solo se ejecuta si se llama al script, no si se carga con ". .\Informe-Equipo.ps1" (pruebas).
if ($MyInvocation.InvocationName -ne '.') {
    if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) {
        Write-Error 'Este script necesita Windows (CIM). En macOS o Linux usa bash/informe-equipo.sh.'
        exit 1
    }
    $datos = Get-DatosEquipo -Anonimo:$Anonimo
    $informe = if ($Formato -eq 'Markdown') { ConvertTo-InformeMarkdown $datos } else { ConvertTo-InformeTexto $datos }
    $informe
    if ($Salida) {
        Set-Content -Path $Salida -Value $informe -Encoding utf8
        Write-Host "Informe guardado en $Salida" -ForegroundColor Green
    }
}
