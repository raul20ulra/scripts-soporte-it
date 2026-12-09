<#
.SYNOPSIS
    Da de alta usuarios locales de Windows en lote a partir de un CSV.

.DESCRIPTION
    Lee un CSV con las columnas Nombre, Apellido, Departamento y Grupo, genera un
    nombre de usuario único (nombre.apellido, sin acentos, máximo 20 caracteres),
    una contraseña temporal segura y añade cada cuenta a su grupo local.

    Admite -WhatIf para ver lo que haría sin crear nada. Necesita ejecutarse
    como administrador para crear cuentas de verdad.

    Las contraseñas solo se escriben si se indica -ExportarCredenciales; ese
    archivo hay que entregarlo por un canal seguro y borrarlo después.

.PARAMETER Csv
    Ruta del CSV. Ver powershell/ejemplos/usuarios.csv (datos ficticios).

.PARAMETER ExportarCredenciales
    Ruta de un CSV donde guardar usuario y contraseña temporal.

.EXAMPLE
    .\Nuevos-Usuarios.ps1 -Csv .\ejemplos\usuarios.csv -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$Csv,

    [string]$ExportarCredenciales
)

Set-StrictMode -Version Latest

function ConvertTo-NombreUsuario {
    <# "José Ángel" "Muñoz Pérez" -> "jose.munoz" (primer nombre y primer apellido). #>
    param([string]$Nombre, [string]$Apellido)
    $base = '{0}.{1}' -f ($Nombre.Trim() -split '\s+')[0], ($Apellido.Trim() -split '\s+')[0]
    # Quita acentos: separa la letra de su tilde (FormD) y descarta las tildes.
    $sinAcentos = -join ($base.Normalize([Text.NormalizationForm]::FormD).ToCharArray() |
        Where-Object { [Globalization.CharUnicodeInfo]::GetUnicodeCategory($_) -ne 'NonSpacingMark' })
    $limpio = ($sinAcentos.ToLowerInvariant() -replace '[^a-z0-9.]', '')
    # Las cuentas locales de Windows admiten como máximo 20 caracteres.
    if ($limpio.Length -gt 20) { $limpio = $limpio.Substring(0, 20) }
    return $limpio.TrimEnd('.')
}

function Get-NombreUnico {
    <# Añade 2, 3… si el nombre ya existe, sin pasarse de 20 caracteres. #>
    param([string]$Nombre, [string[]]$Existentes = @())
    $ocupados = @($Existentes | ForEach-Object { $_.ToLowerInvariant() })
    if ($ocupados -notcontains $Nombre) { return $Nombre }
    $n = 2
    while ($true) {
        $sufijo = "$n"
        $candidato = $Nombre.Substring(0, [Math]::Min($Nombre.Length, 20 - $sufijo.Length)) + $sufijo
        if ($ocupados -notcontains $candidato) { return $candidato }
        $n++
    }
}

function New-ContrasenaTemporal {
    <# Contraseña aleatoria criptográfica con mayúscula, minúscula, número y símbolo. #>
    param([ValidateRange(12, 64)] [int]$Longitud = 16)
    # Sin caracteres que se confunden al dictarla (0/O, 1/l/I).
    $grupos = 'ABCDEFGHJKLMNPQRSTUVWXYZ', 'abcdefghijkmnpqrstuvwxyz', '23456789', '!@#$%*-_=+?'
    $todos = -join $grupos
    $aleatorio = [Security.Cryptography.RandomNumberGenerator]::Create()
    $byte = [byte[]]::new(4)
    function Get-Indice([int]$Maximo) {
        $aleatorio.GetBytes($byte)
        return [int]([BitConverter]::ToUInt32($byte, 0) % [uint32]$Maximo)
    }
    $letras = [System.Collections.Generic.List[char]]::new()
    foreach ($g in $grupos) { $letras.Add($g[(Get-Indice $g.Length)]) }
    while ($letras.Count -lt $Longitud) { $letras.Add($todos[(Get-Indice $todos.Length)]) }
    # Mezcla (Fisher-Yates) para que el orden de los grupos no sea predecible.
    for ($i = $letras.Count - 1; $i -gt 0; $i--) {
        $j = Get-Indice ($i + 1)
        $tmp = $letras[$i]; $letras[$i] = $letras[$j]; $letras[$j] = $tmp
    }
    return -join $letras
}

function Import-ListaUsuarios {
    <# Lee y valida el CSV. Lanza un error claro si faltan columnas o datos. #>
    param([string]$Ruta)
    $ColumnasObligatorias = 'Nombre', 'Apellido', 'Departamento', 'Grupo'
    $filas = @(Import-Csv -Path $Ruta -Encoding utf8)
    if ($filas.Count -eq 0) { throw "El CSV está vacío: $Ruta" }
    $columnas = $filas[0].PSObject.Properties.Name
    $faltan = $ColumnasObligatorias | Where-Object { $columnas -notcontains $_ }
    if ($faltan) { throw "Faltan columnas en el CSV: $($faltan -join ', ')" }
    $linea = 1
    foreach ($f in $filas) {
        $linea++
        foreach ($c in 'Nombre', 'Apellido', 'Grupo') {
            if ([string]::IsNullOrWhiteSpace($f.$c)) { throw "Línea ${linea}: la columna $c está vacía" }
        }
    }
    return $filas
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not (Get-Command New-LocalUser -ErrorAction SilentlyContinue)) {
        Write-Error 'Este script necesita Windows (módulo Microsoft.PowerShell.LocalAccounts).'
        exit 1
    }
    $filas = Import-ListaUsuarios $Csv
    $existentes = @(Get-LocalUser | Select-Object -ExpandProperty Name)
    $resumen = @()

    foreach ($f in $filas) {
        $usuario = Get-NombreUnico (ConvertTo-NombreUsuario $f.Nombre $f.Apellido) $existentes
        $existentes += $usuario
        $completo = '{0} {1}' -f $f.Nombre.Trim(), $f.Apellido.Trim()

        if ($PSCmdlet.ShouldProcess("$usuario ($completo) → grupo $($f.Grupo)", 'Crear usuario local')) {
            $clave = New-ContrasenaTemporal
            $segura = ConvertTo-SecureString $clave -AsPlainText -Force
            New-LocalUser -Name $usuario -FullName $completo -Description $f.Departamento -Password $segura -ErrorAction Stop | Out-Null
            Add-LocalGroupMember -Group $f.Grupo -Member $usuario -ErrorAction Stop
            # Obliga a cambiar la contraseña temporal en el primer inicio de sesión.
            & net user $usuario /logonpasswordchg:yes | Out-Null
            $resumen += [pscustomobject]@{ Usuario = $usuario; Nombre = $completo; Grupo = $f.Grupo; Clave = $clave }
        }
        else {
            $resumen += [pscustomobject]@{ Usuario = $usuario; Nombre = $completo; Grupo = $f.Grupo; Clave = '(simulación)' }
        }
    }

    $resumen | Select-Object Usuario, Nombre, Grupo | Format-Table -AutoSize
    if ($ExportarCredenciales -and -not $WhatIfPreference) {
        $resumen | Export-Csv -Path $ExportarCredenciales -NoTypeInformation -Encoding utf8
        Write-Warning "Contraseñas temporales guardadas en $ExportarCredenciales. Entrégalas por un canal seguro y borra el archivo."
    }
}
