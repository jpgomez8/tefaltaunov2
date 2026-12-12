param(
    [Parameter(Mandatory)][string]$Psql,
    [Parameter(Mandatory)][int]$Puerto,
    [Parameter(Mandatory)][string]$DirectorioEvidencia
)
$ErrorActionPreference = 'Stop'
$admin = @('-X','-w','-qAt','-v','ON_ERROR_STOP=1','-h','127.0.0.1','-p',"$Puerto",
           '-U','salepichanga_restore_admin')
$identity = & $Psql @admin -d salepichanga_db -c "SELECT system_identifier || '|' || current_setting('port') || '|' || current_setting('data_directory') FROM pg_control_system()"
$dir = (Resolve-Path (Join-Path $DirectorioEvidencia 'cluster')).Path
if ($LASTEXITCODE -or -not $identity) { throw 'No se pudo identificar el clúster de rendimiento' }
$server,$port,$serverDir = $identity.Split('|')
if ($server -ne '7715991822231725152' -or $port -ne "$Puerto" -or
    (Resolve-Path $serverDir).Path -ne $dir) { throw 'Destino de carga incorrecto' }
$pgbench = Join-Path (Split-Path -Parent $Psql) 'pgbench.exe'
if (-not (Test-Path -LiteralPath $pgbench)) { throw 'pgbench no está instalado' }
$archive = Join-Path $DirectorioEvidencia ('fgh_rendimiento_' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $archive
"EVIDENCIA-H|$archive"
$configuration = & $Psql @admin -d salepichanga_db -c "SELECT name||'='||setting||coalesce(unit,'') FROM pg_settings WHERE name IN ('server_version','shared_buffers','work_mem','max_connections','autovacuum','effective_cache_size','max_parallel_workers') ORDER BY name"
if ($LASTEXITCODE) { throw 'No se pudo capturar configuración' }
@($configuration) + @("CPU_lógicas=$([Environment]::ProcessorCount)",
    "Memoria_disponible_proceso_bytes=$([GC]::GetGCMemoryInfo().TotalAvailableMemoryBytes)") |
    Set-Content -LiteralPath (Join-Path $archive 'entorno.txt')
$metrics = foreach ($scale in 1000,10000,100000) {
    $space = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($dir)).AvailableFreeSpace
    if ($space -lt 3GB) { throw "Espacio inferior al mínimo de 3 GiB antes de $scale" }
    $db = 'fgh_carga_' + [guid]::NewGuid().ToString('N')
    & $Psql @admin -d postgres -c "CREATE DATABASE $db TEMPLATE salepichanga_db"
    if ($LASTEXITCODE) { throw "No se pudo preparar la base para $scale" }
    try {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        & $Psql @admin -d $db -v "volumen=$scale" -f (Join-Path $PSScriptRoot 'rendimiento_semillas.sql') |
            Set-Content -LiteralPath (Join-Path $archive "semillas_$scale.txt")
        if ($LASTEXITCODE) { throw "Generación fallida para $scale" }
        $size = & $Psql @admin -d $db -c "SELECT pg_database_size(current_database());"
        $rows = & $Psql @admin -d $db -c "SELECT format('SELECT %L, count(*), pg_relation_size(%L), pg_indexes_size(%L), pg_total_relation_size(%L), n_dead_tup, autovacuum_count FROM %I.%I CROSS JOIN pg_stat_user_tables WHERE relid=%L::regclass GROUP BY n_dead_tup, autovacuum_count;', relname, 'public.'||relname, 'public.'||relname, 'public.'||relname, schemaname, relname, 'public.'||relname) FROM pg_stat_user_tables WHERE schemaname='public' ORDER BY relname;"
        $statistics = $rows -join [Environment]::NewLine | & $Psql @admin -d $db -F ',' -f -
        if ($LASTEXITCODE) { throw "Estadísticas incompletas para $scale" }
        @('tabla,filas,heap_bytes,indices_bytes,total_bytes,tuplas_muertas_estimadas,autovacuum') + @($statistics) |
             Set-Content -LiteralPath (Join-Path $archive "tablas_$scale.csv")
        "CARGA|$scale|$size|$($clock.ElapsedMilliseconds)|$space" | Write-Host
        foreach ($round in 1,2,3) {
            & $Psql @admin -d $db -f (Join-Path $PSScriptRoot 'rendimiento_planes.sql') |
                Set-Content -LiteralPath (Join-Path $archive "planes_${scale}_$round.txt")
            if ($LASTEXITCODE) { throw "Planes incompletos para $scale ronda $round" }
        }
        & $Psql @admin -d $db -f (Join-Path $PSScriptRoot 'rendimiento_escrituras.sql') |
            Set-Content -LiteralPath (Join-Path $archive "escrituras_$scale.txt")
        if ($LASTEXITCODE) { throw "Medición de escrituras incompleta para $scale" }
        foreach ($clients in 1,5,10) {
            $prefix = Join-Path $archive "pgbench_${scale}_$clients"
            $argsBench = @('-n','-h','127.0.0.1','-p',"$Puerto",'-U','salepichanga_restore_admin',
                '-c',"$clients",'-j','1','-T','4','-R','100','-l',"--log-prefix=$prefix",
                '-D',('filas='+($scale / 40)),'-f',(Join-Path $PSScriptRoot 'rendimiento_pgbench.sql'),$db)
            $raw = & $pgbench @argsBench 2>&1 | Out-String
            if ($LASTEXITCODE) { throw "pgbench falló en $scale/${clients}: $raw" }
            $raw | Set-Content -LiteralPath "$prefix.txt"
            $samples = @(Get-ChildItem -LiteralPath $archive -Filter ("pgbench_${scale}_$clients.*") |
                Where-Object Extension -Match '^\.\d+$' | ForEach-Object {
                    Get-Content -LiteralPath $_.FullName | ForEach-Object {
                        if ($_ -match '^\d+\s+\d+\s+(\d+)\s') { [double]$Matches[1] / 1000 }
                    }
                } | Sort-Object)
            if (-not $samples.Count) { throw "No se registraron latencias en $scale/$clients" }
            $p50 = $samples[[math]::Ceiling(0.50 * $samples.Count) - 1]
            $p95 = $samples[[math]::Ceiling(0.95 * $samples.Count) - 1]
            $tps = [regex]::Match($raw,'(?m)^tps = (\d+(?:\.\d+)?)').Groups[1].Value
            $failed = [regex]::Match($raw,'(?m)^number of failed transactions: (\d+)').Groups[1].Value
            [pscustomobject]@{
                usuarios_sinteticos=$scale; conexiones=$clients; bytes_base=$size; muestras=$samples.Count;
                tps=$tps; media_ms=[math]::Round(($samples|Measure-Object -Average).Average,3);
                p50_ms=[math]::Round($p50,3); p95_ms=[math]::Round($p95,3); errores=$failed
            }
        }
    } finally {
        & $Psql @admin -d postgres -c "DROP DATABASE $db"
        if ($LASTEXITCODE) { throw "No se pudo retirar la base desechable de $scale" }
    }
}
$metrics | Export-Csv -LiteralPath (Join-Path $archive 'metricas.csv') -Encoding utf8
$metrics | ConvertTo-Json -Compress
