@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Write-Host es intencionado: salida en color para el técnico, no datos para tuberías.
        'PSAvoidUsingWriteHost',
        # La contraseña temporal se genera en texto para poder entregarla; se convierte a SecureString antes de usarla.
        'PSAvoidUsingConvertToSecureStringWithPlainText',
        # Los nombres de las funciones están en español (Datos, Usuarios…): la regla solo entiende el inglés.
        'PSUseSingularNouns',
        # New-Resultado y New-ContrasenaTemporal solo crean objetos en memoria, no cambian el sistema.
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
