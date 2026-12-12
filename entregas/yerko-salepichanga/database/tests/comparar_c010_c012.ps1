param(
    [Parameter(Mandatory)][string]$Psql,
    [Parameter(Mandatory)][int]$Puerto,
    [Parameter(Mandatory)][string]$DirectorioEvidencia
)

$ErrorActionPreference = 'Stop'
$admin = @('-X','-w','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',"$Puerto",
           '-U','salepichanga_restore_admin')
$source = & $Psql @admin -d salepichanga_db -c "SELECT system_identifier || '|' || current_setting('port') || '|' || current_setting('data_directory') FROM pg_control_system()"
$dataDirectory = (Resolve-Path (Join-Path $DirectorioEvidencia 'cluster')).Path
if ($LASTEXITCODE -or -not $source) { throw 'No se pudo identificar el clúster de comparación' }
$server,$port,$path = $source.Split('|')
if ($server -ne '7715991822231725152' -or $port -ne "$Puerto" -or
    (Resolve-Path $path).Path -ne $dataDirectory -or
    [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dataDirectory)).AvailableFreeSpace -lt 3GB) {
    throw 'Destino o espacio insuficiente para la comparación'
}

$databaseDir = Split-Path -Parent $PSScriptRoot
$archive = Join-Path $DirectorioEvidencia ('fgh_comparativo_' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $archive
Write-Output "COMPARATIVO|$archive"
$db = 'fgh_carga_' + [guid]::NewGuid().ToString('N')
$pgbench = Join-Path (Split-Path -Parent $Psql) 'pgbench.exe'
if (-not (Test-Path -LiteralPath $pgbench)) { throw 'pgbench no disponible' }

function Read-Fingerprints {
    $answer = & $Psql @admin -d $db -f (Join-Path $PSScriptRoot 'huella_datos_aislado.sql')
    if ($LASTEXITCODE -or @($answer).Count -ne 12) { throw 'Huella de la base de comparación incorrecta' }
    $answer -join [Environment]::NewLine
}

function Invoke-Version([string[]]$Files) {
    foreach ($relative in $Files) {
        $body = [IO.File]::ReadAllText((Join-Path $databaseDir $relative))
        $baseGuard = "current_database()<>'salepichanga_db'"
        if ([regex]::Matches($body,[regex]::Escape($baseGuard)).Count -ne 1 -or
            -not $body.Contains('7715991822231725152') -or $db -notmatch '^fgh_carga_[0-9a-f]{32}$') {
            throw 'La migración aislada no tiene las guardas esperadas'
        }
        $runtime = Join-Path $archive ($relative -replace '/','_')
        $body = $body.Replace($baseGuard,"current_database()<>'$db'")
        [IO.File]::WriteAllText($runtime,$body,[Text.UTF8Encoding]::new($false))
        & $Psql @admin -d $db -f $runtime
        if ($LASTEXITCODE) { throw "Falló la transición de versión $relative" }
    }
}

& $Psql @admin -d postgres -c "CREATE DATABASE $db TEMPLATE salepichanga_db;"
if ($LASTEXITCODE) { throw 'No se pudo crear la copia desechable' }
try {
    & $Psql @admin -d $db -v volumen=10000 -f (Join-Path $PSScriptRoot 'rendimiento_semillas.sql') |
        Set-Content -LiteralPath (Join-Path $archive 'semillas.txt')
    if ($LASTEXITCODE) { throw 'Falló la generación de la carga comparativa' }
    $base = Read-Fingerprints
    $rows = foreach ($round in 1..4) {
        if ($round -eq 2) {
            Invoke-Version @('migrations/C011_aislamiento_escrituras.sql','migrations/C012_orden_bloqueo_inscripcion.sql')
        } elseif ($round -eq 4) {
            Invoke-Version @('rollback/C012_orden_bloqueo_inscripcion.sql','rollback/C011_aislamiento_escrituras.sql')
        }
        $version = if ($round -in 2,3) {'C012'} else {'C010'}
        $prefix = "r${round}_$version"
        & $Psql @admin -d $db -f (Join-Path $PSScriptRoot 'rendimiento_planes.sql') |
            Set-Content -LiteralPath (Join-Path $archive "${prefix}_planes.txt")
        if ($LASTEXITCODE) { throw "Fallaron los planes $prefix" }
        foreach ($repeat in 1,2) {
            & $Psql @admin -d $db -f (Join-Path $PSScriptRoot 'rendimiento_escrituras.sql') |
                Set-Content -LiteralPath (Join-Path $archive "${prefix}_escrituras_$repeat.txt")
            if ($LASTEXITCODE) { throw "Fallaron las escrituras $prefix" }
        }
        $logPrefix = Join-Path $archive "${prefix}_muestras"
        $seed = if ($round -le 2) {12010} else {12012}
        $argsBench = @('-n','-h','127.0.0.1','-p',"$Puerto",'-U','salepichanga_restore_admin',
            '-c','5','-j','1','-t','100','-R','100',"--random-seed=$seed",'-l',"--log-prefix=$logPrefix",'-D','filas=250','-f',
            (Join-Path $PSScriptRoot 'rendimiento_pgbench.sql'),$db)
        $benchmark = & $pgbench @argsBench 2>&1 | Out-String
        if ($LASTEXITCODE) { throw "Falló pgbench en $prefix" }
        $benchmark | Set-Content -LiteralPath (Join-Path $archive "${prefix}_pgbench.txt")
        if ((Read-Fingerprints) -cne $base) { throw "Cambió la huella de filas en $prefix" }
        $failed = [regex]::Match($benchmark,'(?m)^number of failed transactions: (\d+)').Groups[1].Value
        if ($failed -ne '0') { throw "Errores de transacción en $prefix" }
        $samples = @(Get-ChildItem -LiteralPath $archive -Filter "${prefix}_muestras.*" |
            Where-Object Extension -Match '^\.\d+$' | ForEach-Object {
                Get-Content -LiteralPath $_.FullName | ForEach-Object {
                    if ($_ -match '^\d+\s+\d+\s+(\d+)\s') { [double]$Matches[1]/1000 }
                }
            } | Sort-Object)
        if ($samples.Count -ne 500) { throw "Muestras incompletas en $prefix" }
        [pscustomobject]@{
            ronda=$round; version=$version; semilla=$seed; muestras=$samples.Count
            tps=[regex]::Match($benchmark,'(?m)^tps = (\d+(?:\.\d+)?)').Groups[1].Value
            latencia_media_ms=[regex]::Match($benchmark,'(?m)^latency average = (\d+(?:\.\d+)?)').Groups[1].Value
            p95_ms=$samples[[math]::Ceiling(0.95*$samples.Count)-1]
            errores=$failed; huellas='iguales'
        }
    }
    $rows | Export-Csv -LiteralPath (Join-Path $archive 'comparativo_pgbench.csv') -Encoding utf8
    $rows | ConvertTo-Json -Compress
} finally {
    if ($db -notmatch '^fgh_carga_[0-9a-f]{32}$') { throw 'Nombre de base desechable inválido' }
    & $Psql @admin -d postgres -c "DROP DATABASE $db;"
    if ($LASTEXITCODE) { throw 'No se pudo retirar la base desechable de comparación' }
}
