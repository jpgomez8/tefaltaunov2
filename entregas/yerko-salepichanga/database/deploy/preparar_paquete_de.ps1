param(
    [Parameter(Mandatory)][string]$DirectorioSalida,
    [switch]$EnsayoAislado,
    [switch]$Continuacion,
    [switch]$Concurrencia
)
$ErrorActionPreference = 'Stop'
$databaseDir = Split-Path -Parent $PSScriptRoot
$units = if ($EnsayoAislado) {
    @{
        aplicar = @('migrations/C006_funciones_minimo_privilegio.sql', 'migrations/C007_propietario_aplicativo.sql')
        revertir = @('rollback/C007_propietario_aplicativo.sql', 'rollback/C006_funciones_minimo_privilegio.sql')
    }
} else {
    @{
        aplicar = @('deploy/salepichanga_aplicar_C006.sql','deploy/salepichanga_aplicar_C007.sql')
        revertir = @('deploy/salepichanga_revertir_C007.sql','deploy/salepichanga_revertir_C006.sql')
    }
}
$newline = [Environment]::NewLine
$version = 'C006_C007'
if ($Continuacion) {
    $version = 'C008_C009'
    $units = if ($EnsayoAislado) {
        @{
            aplicar = @('migrations/C008_integridad_reconfirmacion.sql', 'migrations/C009_consulta_cupos_app.sql')
            revertir = @('rollback/C009_consulta_cupos_app.sql', 'rollback/C008_integridad_reconfirmacion.sql')
        }
    } else {
        @{
            aplicar = @('deploy/salepichanga_aplicar_C008.sql','deploy/salepichanga_aplicar_C009.sql')
            revertir = @('deploy/salepichanga_revertir_C009.sql','deploy/salepichanga_revertir_C008.sql')
        }
    }
}
if ($Concurrencia) {
    $version = 'C011_C012'
    $units = if ($EnsayoAislado) {
        @{
            aplicar = @('migrations/C011_aislamiento_escrituras.sql','migrations/C012_orden_bloqueo_inscripcion.sql')
            revertir = @('rollback/C012_orden_bloqueo_inscripcion.sql','rollback/C011_aislamiento_escrituras.sql')
        }
    } else {
        @{
            aplicar = @('deploy/salepichanga_aplicar_C011.sql','deploy/salepichanga_aplicar_C012.sql')
            revertir = @('deploy/salepichanga_revertir_C012.sql','deploy/salepichanga_revertir_C011.sql')
        }
    }
}
foreach ($order in 'aplicar','revertir') {
    $parts = foreach ($relative in $units[$order]) {
        $path = Join-Path $databaseDir $relative
        $body = [IO.File]::ReadAllText($path).Replace(([string][char]13+[char]10),[string][char]10)
        if ([regex]::Matches($body,'(?m)^BEGIN;$').Count -ne 1 -or
            [regex]::Matches($body,'(?m)^COMMIT;$').Count -ne 1) { throw "Transacción inesperada en $relative" }
        $body = $body -replace '(?m)^\\set ON_ERROR_STOP on\s*$', ''
        $body = $body -replace '(?m)^(BEGIN|COMMIT);\s*$', ''
        "-- $relative" + $newline + $body.Trim()
    }
    $target = Join-Path $DirectorioSalida ("salepichanga_" + $order + "_" + $version + ".sql")
    $sql = '\set ON_ERROR_STOP on' + $newline + 'BEGIN;' + $newline +
        ($parts -join ($newline * 2)) + $newline + 'COMMIT;' + $newline
    $handle = [IO.File]::Open($target, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($sql)
        $handle.Write($bytes,0,$bytes.Length)
    } finally {
        $handle.Dispose()
    }
    Get-FileHash -LiteralPath $target
}
