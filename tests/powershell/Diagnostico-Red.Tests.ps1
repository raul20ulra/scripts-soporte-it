# Pruebas de powershell/Diagnostico-Red.ps1 con la red simulada.
BeforeAll {
    # Cmdlets de Windows que no existen en Linux: se declaran para poder simularlos.
    function Get-NetIPConfiguration { }
    function Get-DnsClientServerAddress { [CmdletBinding()] param($AddressFamily) }
    function Resolve-DnsName { [CmdletBinding()] param($Name, $Type, [switch]$QuickTimeout) }
    . "$PSScriptRoot/../../powershell/Diagnostico-Red.ps1"

    function Set-RedSana {
        Mock Get-NetIPConfiguration {
            [pscustomobject]@{ InterfaceAlias = 'Wi-Fi'; NetAdapter = [pscustomobject]@{ Status = 'Up' }
                IPv4Address = [pscustomobject]@{ IPAddress = '192.168.1.20' }
                IPv4DefaultGateway = [pscustomobject]@{ NextHop = '192.168.1.1' } }
        }
        Mock Get-DnsClientServerAddress { [pscustomobject]@{ ServerAddresses = @('192.168.1.1') } }
        Mock Test-Ping { $true }
        Mock Resolve-DnsName { [pscustomobject]@{ Type = 'A'; IPAddress = '185.15.58.224' } }
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200 } }
    }
}

Describe 'Get-Conclusion' {
    It 'todo bien' {
        $r = 'IP', 'Puerta', 'Internet', 'DNS', 'HTTPS' | ForEach-Object { New-Resultado $_ ok '' }
        (Get-Conclusion $r)[0] | Should -Match 'funciona en todos los tramos'
    }
    It 'el primer tramo que falla manda: IP' {
        (Get-Conclusion @((New-Resultado IP fallo ''), (New-Resultado Internet fallo '')))[0] | Should -Match 'propio equipo'
    }
    It 'sin Internet y router dudoso apunta al router' {
        (Get-Conclusion @((New-Resultado IP ok ''), (New-Resultado Puerta aviso ''), (New-Resultado Internet fallo '')))[0] |
            Should -Match 'no llega al router'
    }
    It 'sin Internet con router bien apunta al proveedor' {
        (Get-Conclusion @((New-Resultado IP ok ''), (New-Resultado Puerta ok ''), (New-Resultado Internet fallo '')))[0] |
            Should -Match 'no salida a Internet'
    }
    It 'solo DNS' {
        (Get-Conclusion @((New-Resultado Internet ok ''), (New-Resultado DNS fallo '')))[0] | Should -Match 'DNS'
    }
    It 'solo HTTPS' {
        (Get-Conclusion @((New-Resultado DNS ok ''), (New-Resultado HTTPS fallo '')))[0] | Should -Match 'HTTPS'
    }
}

Describe 'Invoke-Diagnostico' {
    BeforeEach { Set-RedSana }

    It 'con la red sana todos los tramos salen ok' {
        $r = Invoke-Diagnostico -Destino 1.1.1.1 -Dominio www.wikipedia.org -Espera 1
        $r.Estado | Should -Not -Contain 'fallo'
        $r.Count | Should -Be 5
    }
    It 'detecta una IP autoasignada (sin DHCP)' {
        Mock Get-NetIPConfiguration {
            [pscustomobject]@{ InterfaceAlias = 'Ethernet'; NetAdapter = [pscustomobject]@{ Status = 'Up' }
                IPv4Address = [pscustomobject]@{ IPAddress = '169.254.3.4' }
                IPv4DefaultGateway = [pscustomobject]@{ NextHop = '192.168.1.1' } }
        }
        (Invoke-Diagnostico -Destino 1.1.1.1 -Dominio x -Espera 1 | Where-Object Tramo -eq 'IP').Detalle | Should -Match 'DHCP'
    }
    It 'sin ruta por defecto falla el tramo IP' {
        Mock Get-NetIPConfiguration { }
        (Invoke-Diagnostico -Destino 1.1.1.1 -Dominio x -Espera 1 | Where-Object Tramo -eq 'IP').Estado | Should -Be 'fallo'
    }
    It 'un router que no contesta al ping es solo un aviso' {
        Mock Test-Ping { $false } -ParameterFilter { $Equipo -eq '192.168.1.1' }
        (Invoke-Diagnostico -Destino 1.1.1.1 -Dominio x -Espera 1 | Where-Object Tramo -eq 'Puerta').Estado | Should -Be 'aviso'
    }
    It 'un fallo de DNS se marca en su tramo' {
        Mock Resolve-DnsName { throw 'no existe' }
        (Invoke-Diagnostico -Destino 1.1.1.1 -Dominio x -Espera 1 | Where-Object Tramo -eq 'DNS').Estado | Should -Be 'fallo'
    }
}
