<#
.SYNOPSIS
    Comprueba la conexión de un equipo Windows por tramos y dice dónde falla.

.DESCRIPTION
    Orden: IP local (y DHCP) → puerta de enlace → Internet por IP → DNS → HTTPS.
    El primer tramo que falla explica los siguientes, y la conclusión lo indica.
    Código de salida: 0 si todo va bien, 1 si alguna prueba falla.

.PARAMETER Destino
    IP externa para el ping. Por defecto 1.1.1.1.

.PARAMETER Dominio
    Dominio para probar DNS y HTTPS. Por defecto www.wikipedia.org.

.PARAMETER Espera
    Segundos máximos por prueba. Por defecto 3.

.EXAMPLE
    .\Diagnostico-Red.ps1 -Dominio intranet.empresa.local
#>
[CmdletBinding()]
param(
    [string]$Destino = '1.1.1.1',
    [string]$Dominio = 'www.wikipedia.org',
    [ValidateRange(1, 60)]
    [int]$Espera = 3
)

Set-StrictMode -Version Latest

function New-Resultado {
    param(
        [ValidateSet('IP', 'Puerta', 'Internet', 'DNS', 'HTTPS')] [string]$Tramo,
        [ValidateSet('ok', 'fallo', 'aviso')] [string]$Estado,
        [string]$Detalle
    )
    [pscustomobject]@{ Tramo = $Tramo; Estado = $Estado; Detalle = $Detalle }
}

function Get-Conclusion {
    <# Recibe los resultados y devuelve el diagnóstico en dos líneas. #>
    param([object[]]$Resultados)
    $estado = @{}
    foreach ($r in $Resultados) { $estado[$r.Tramo] = $r.Estado }

    if ($estado['IP'] -eq 'fallo') {
        return 'El problema está en el propio equipo o en su conexión al router.',
               'Revisar cable o wifi, ipconfig /renew y reiniciar el adaptador de red.'
    }
    if ($estado['Internet'] -eq 'fallo' -and $estado['Puerta'] -ne 'ok') {
        return 'El equipo no llega al router o el router no tiene salida.',
               'Revisar el router (luces, reinicio) y que el equipo esté en la red correcta.'
    }
    if ($estado['Internet'] -eq 'fallo') {
        return 'Hay red local pero no salida a Internet.',
               'Revisar la línea del proveedor o el cortafuegos del router.'
    }
    if ($estado['DNS'] -eq 'fallo') {
        return 'Hay Internet pero falla la resolución de nombres (DNS).',
               'Probar otros servidores DNS o vaciar la caché con ipconfig /flushdns.'
    }
    if ($estado['HTTPS'] -eq 'fallo') {
        return 'Hay Internet y DNS, pero no carga la web por HTTPS.',
               'Revisar proxy, cortafuegos, fecha y hora del equipo o el filtrado de contenidos.'
    }
    return 'La conexión funciona en todos los tramos.', ''
}

function Test-Ping {
    param([string]$Equipo, [int]$Espera)
    try {
        $ping = [System.Net.NetworkInformation.Ping]::new()
        return ($ping.Send($Equipo, $Espera * 1000).Status -eq 'Success')
    }
    catch { return $false }
}

function Invoke-Diagnostico {
    param([string]$Destino, [string]$Dominio, [int]$Espera)
    $resultados = @()

    # 1. IP local y puerta de enlace de la interfaz con ruta por defecto
    $config = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1
    if (-not $config) {
        $resultados += New-Resultado IP fallo 'No hay ruta por defecto: ¿cable suelto o wifi desconectado?'
    }
    else {
        $ip = ($config.IPv4Address | Select-Object -First 1).IPAddress
        if ($ip -like '169.254.*') {
            $resultados += New-Resultado IP fallo "$($config.InterfaceAlias) tiene $ip (autoasignada): el router no ha dado IP por DHCP"
        }
        else {
            $resultados += New-Resultado IP ok "$($config.InterfaceAlias) · $ip"
        }

        # 2. Puerta de enlace (algunos routers no contestan al ping: es solo un aviso)
        $gw = $config.IPv4DefaultGateway.NextHop
        if (Test-Ping $gw $Espera) { $resultados += New-Resultado Puerta ok "$gw responde" }
        else { $resultados += New-Resultado Puerta aviso "$gw no responde al ping (algunos routers lo bloquean)" }
    }

    # 3. Internet por IP
    if (Test-Ping $Destino $Espera) { $resultados += New-Resultado Internet ok "$Destino responde" }
    else { $resultados += New-Resultado Internet fallo "$Destino no responde" }

    # 4. DNS
    $servidores = (Get-DnsClientServerAddress -AddressFamily IPv4 | Select-Object -ExpandProperty ServerAddresses -Unique | Select-Object -First 3) -join ' '
    try {
        $ipDominio = (Resolve-DnsName $Dominio -Type A -QuickTimeout -ErrorAction Stop | Where-Object Type -eq 'A' | Select-Object -First 1).IPAddress
        $resultados += New-Resultado DNS ok "$Dominio → $ipDominio (servidores: $servidores)"
    }
    catch {
        $resultados += New-Resultado DNS fallo "No se resuelve $Dominio (servidores: $servidores)"
    }

    # 5. HTTPS
    try {
        $respuesta = Invoke-WebRequest "https://$Dominio" -UseBasicParsing -TimeoutSec $Espera -Method Head -ErrorAction Stop
        $resultados += New-Resultado HTTPS ok "https://$Dominio responde ($($respuesta.StatusCode))"
    }
    catch {
        $resultados += New-Resultado HTTPS fallo "https://$Dominio no responde"
    }

    return $resultados
}

function Write-Resultados {
    param([object[]]$Resultados)
    $nombres = @{ IP = 'IP local'; Puerta = 'Puerta de enlace'; Internet = 'Internet (IP)'; DNS = 'DNS'; HTTPS = 'HTTPS' }
    $colores = @{ ok = 'Green'; fallo = 'Red'; aviso = 'Yellow' }
    $marcas = @{ ok = '[  OK ]'; fallo = '[FALLO]'; aviso = '[AVISO]' }
    foreach ($r in $Resultados) {
        Write-Host $marcas[$r.Estado] -ForegroundColor $colores[$r.Estado] -NoNewline
        Write-Host (' {0,-20} {1}' -f $nombres[$r.Tramo], $r.Detalle)
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not (Get-Command Get-NetIPConfiguration -ErrorAction SilentlyContinue)) {
        Write-Error 'Este script necesita Windows. En macOS o Linux usa bash/diagnostico-red.sh.'
        exit 1
    }
    Write-Host "Diagnóstico de red · $(Get-Date -Format 'yyyy-MM-dd HH:mm')`n"
    $resultados = Invoke-Diagnostico -Destino $Destino -Dominio $Dominio -Espera $Espera
    Write-Resultados $resultados
    $conclusion = Get-Conclusion $resultados
    Write-Host "`nDiagnóstico: $($conclusion[0])"
    if ($conclusion[1]) { Write-Host $conclusion[1] }
    if ($resultados.Estado -contains 'fallo') { exit 1 } else { exit 0 }
}
