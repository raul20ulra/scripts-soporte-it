# Pruebas de las funciones de powershell/Nuevos-Usuarios.ps1 (no crea cuentas).
BeforeAll {
    $script:Ejemplo = "$PSScriptRoot/../../powershell/ejemplos/usuarios.csv"
    . "$PSScriptRoot/../../powershell/Nuevos-Usuarios.ps1" -Csv $script:Ejemplo
}

Describe 'ConvertTo-NombreUsuario' {
    It 'quita acentos y eñes y usa primer nombre y primer apellido' {
        ConvertTo-NombreUsuario 'José Ángel' 'Muñoz Pérez' | Should -Be 'jose.munoz'
    }
    It 'no pasa de 20 caracteres ni acaba en punto' {
        $u = ConvertTo-NombreUsuario 'Maximiliano' 'Villavicencio'
        $u.Length | Should -BeLessOrEqual 20
        $u | Should -Not -Match '\.$'
    }
    It 'descarta símbolos raros' {
        ConvertTo-NombreUsuario "  Ana-María " "O'Neill" | Should -Be 'anamaria.oneill'
    }
}

Describe 'Get-NombreUnico' {
    It 'devuelve el nombre si está libre' {
        Get-NombreUnico 'lucia.martin' @('admin') | Should -Be 'lucia.martin'
    }
    It 'añade un número si ya existe (sin distinguir mayúsculas)' {
        Get-NombreUnico 'lucia.martin' @('Lucia.Martin', 'lucia.martin2') | Should -Be 'lucia.martin3'
    }
    It 'recorta para que el sufijo quepa en 20 caracteres' {
        $largo = 'maximiliano.villavic'   # 20 caracteres
        $u = Get-NombreUnico $largo @($largo)
        $u | Should -Be 'maximiliano.villavi2'
        $u.Length | Should -Be 20
    }
}

Describe 'New-ContrasenaTemporal' {
    It 'tiene la longitud pedida y los cuatro tipos de carácter' {
        $c = New-ContrasenaTemporal -Longitud 16
        $c.Length | Should -Be 16
        $c | Should -MatchExactly '[A-Z]'
        $c | Should -MatchExactly '[a-z]'
        $c | Should -Match '[0-9]'
        $c | Should -Match '[^A-Za-z0-9]'
    }
    It 'no usa caracteres que se confunden (0, O, 1, l, I)' {
        1..50 | ForEach-Object { New-ContrasenaTemporal } | Should -Not -MatchExactly '[0O1lI]'
    }
    It 'no repite contraseñas' {
        $lista = 1..100 | ForEach-Object { New-ContrasenaTemporal }
        ($lista | Select-Object -Unique).Count | Should -Be 100
    }
    It 'rechaza longitudes inseguras' {
        { New-ContrasenaTemporal -Longitud 8 } | Should -Throw
    }
}

Describe 'Import-ListaUsuarios' {
    It 'lee el ejemplo con acentos' {
        $filas = Import-ListaUsuarios $script:Ejemplo
        $filas.Count | Should -Be 4
        $filas[1].Nombre | Should -Be 'José Ángel'
    }
    It 'avisa de las columnas que faltan' {
        $csv = Join-Path $TestDrive 'mal.csv'
        "Nombre,Apellido`nAna,Ruiz" | Set-Content $csv -Encoding utf8
        { Import-ListaUsuarios $csv } | Should -Throw '*Departamento, Grupo*'
    }
    It 'indica la línea con datos vacíos' {
        $csv = Join-Path $TestDrive 'vacio.csv'
        "Nombre,Apellido,Departamento,Grupo`nAna,Ruiz,Ventas,Usuarios`nLuis,,Ventas,Usuarios" | Set-Content $csv -Encoding utf8
        { Import-ListaUsuarios $csv } | Should -Throw '*Línea 3*Apellido*'
    }
}

Describe 'Alta de usuarios de ejemplo' {
    It 'dos personas con el mismo nombre de usuario reciben nombres distintos' {
        $existentes = @()
        $nombres = foreach ($f in Import-ListaUsuarios $script:Ejemplo) {
            $u = Get-NombreUnico (ConvertTo-NombreUsuario $f.Nombre $f.Apellido) $existentes
            $existentes += $u; $u
        }
        $nombres | Should -Be @('lucia.martin', 'jose.nunez', 'lucia.martin2', 'maximiliano.villavic')
    }
}
