# Pruebas de powershell/Informe-Equipo.ps1 con CIM simulado (funcionan también fuera de Windows).
BeforeAll {
    # Fuera de Windows Get-CimInstance no existe: se declara para poder simularlo.
    function Get-CimInstance { [CmdletBinding()] param($ClassName, $Filter) }
    . "$PSScriptRoot/../../powershell/Informe-Equipo.ps1"

    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_OperatingSystem' } {
        [pscustomobject]@{ Caption = 'Microsoft Windows 11 Pro'; Version = '10.0.26100'; OSArchitecture = '64 bits'
            LastBootUpTime = (Get-Date).AddHours(-26).AddMinutes(-5); FreePhysicalMemory = 4194304 }
    }
    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_ComputerSystem' } {
        [pscustomobject]@{ Manufacturer = 'Fabricante Demo'; Model = 'Portátil 14'; TotalPhysicalMemory = 17179869184 }
    }
    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_BIOS' } { [pscustomobject]@{ SerialNumber = 'DEMO-12345' } }
    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Processor' } {
        [pscustomobject]@{ Name = ' Procesador Demo 8 núcleos '; NumberOfCores = 8; NumberOfLogicalProcessors = 16 }
    }
    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_Battery' } {
        [pscustomobject]@{ EstimatedChargeRemaining = 80; BatteryStatus = 2 }
    }
    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' } {
        [pscustomobject]@{ DeviceID = 'C:'; Size = 512GB; FreeSpace = 128GB }
    }
    Mock Get-CimInstance -ParameterFilter { $ClassName -eq 'Win32_NetworkAdapterConfiguration' } {
        [pscustomobject]@{ Description = 'Wi-Fi'; IPAddress = @('192.168.1.20', 'fe80::1') }
    }
}

Describe 'Format-Bytes' {
    It 'convierte a la unidad adecuada' {
        Format-Bytes 512 | Should -Be '512 B'
        Format-Bytes 1536 | Should -Be '1.5 KB'
        Format-Bytes 17179869184 | Should -Be '16.0 GB'
    }
}

Describe 'Format-Duracion' {
    It 'muestra días, horas y minutos' {
        Format-Duracion ([timespan]::FromMinutes(2)) | Should -Be '2 min'
        Format-Duracion ([timespan]::FromMinutes(61)) | Should -Be '1 h 1 min'
        Format-Duracion ([timespan]::FromHours(25)) | Should -Be '1 d 1 h 0 min'
    }
}

Describe 'Get-DatosEquipo' {
    It 'recoge todas las secciones' {
        $datos = Get-DatosEquipo
        ($datos.Seccion | Select-Object -Unique) | Should -Be @('General', 'Sistema', 'Hardware', 'Discos', 'Red')
    }
    It 'calcula el uso del disco' {
        (Get-DatosEquipo | Where-Object Campo -eq 'C:').Valor | Should -Be '384.0 GB usados de 512.0 GB (75%)'
    }
    It 'se queda solo con la IPv4' {
        (Get-DatosEquipo | Where-Object Seccion -eq 'Red').Valor | Should -Be '192.168.1.20'
    }
    It 'con -Anonimo oculta serie, IP, equipo y usuario' {
        $datos = Get-DatosEquipo -Anonimo
        ($datos | Where-Object Campo -eq 'Número de serie').Valor | Should -Be '(oculto)'
        ($datos | Where-Object Seccion -eq 'Red').Valor | Should -Be '(oculto)'
        ($datos | Where-Object Campo -eq 'Equipo').Valor | Should -Be '(oculto)'
        ($datos.Valor -join ' ') | Should -Not -Match 'DEMO-12345|192\.168'
    }
}

Describe 'Salida' {
    It 'en texto lleva cabecera por sección' {
        ConvertTo-InformeTexto (Get-DatosEquipo) | Should -Match '== Hardware =='
    }
    It 'en Markdown lleva título y tablas' {
        $md = ConvertTo-InformeMarkdown (Get-DatosEquipo)
        $md | Should -Match '^# Informe del equipo'
        $md | Should -Match '\| Campo \| Valor \|'
    }
}
