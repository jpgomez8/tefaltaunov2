param(
    [Parameter(Mandatory)][string]$Respaldo,
    [string]$DirectorioBin = 'C:\Program Files\PostgreSQL\18\bin'
)

$ErrorActionPreference = 'Stop'
$env:PGCLIENTENCODING = 'UTF8'
$databaseDir = Split-Path -Parent $PSScriptRoot
$backupDir = (Resolve-Path -LiteralPath $Respaldo).Path
$manifest = Get-Content -LiteralPath (Join-Path $backupDir 'manifiesto.json') -Raw | ConvertFrom-Json
if ($manifest.migracion -ne 'C012' -or $manifest.origen -ne 'salepichanga_db' -or $manifest.archivos.Count -lt 8) {
    throw 'Manifiesto C012 incorrecto'
}
foreach ($item in $manifest.archivos) {
    if ([IO.Path]::GetFileName($item.nombre) -cne $item.nombre) { throw 'Ruta inválida en manifiesto' }
    $file = Get-Item -LiteralPath (Join-Path $backupDir $item.nombre)
    if ($file.Length -ne $item.bytes -or (Get-FileHash -LiteralPath $file.FullName).Hash -cne $item.sha256) {
        throw "Archivo alterado: $($item.nombre)"
    }
}

$testDir = Join-Path $backupDir ('ensayo_' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $testDir
$dataDir = Join-Path $testDir 'cluster'
$lockFile = Join-Path $testDir 'bootstrap.tmp'
$secret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
$timer = [Diagnostics.Stopwatch]::StartNew()
[IO.File]::WriteAllText($lockFile,$secret+[Environment]::NewLine)
try {
    & (Join-Path $DirectorioBin 'initdb.exe') -D $dataDir -U salepichanga_recovery_admin --auth=scram-sha-256 --encoding=UTF8 --locale=Spanish_Chile.1252 --pwfile=$lockFile > (Join-Path $testDir 'initdb.log')
    if ($LASTEXITCODE) { throw 'initdb falló' }
} finally {
    Remove-Item -LiteralPath $lockFile
}
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start()
$port = $listener.LocalEndpoint.Port
$listener.Stop()
if ($port -eq 5432) { throw 'Puerto coincidente con origen' }
$ctl = Join-Path $DirectorioBin 'pg_ctl.exe'
& $ctl -D $dataDir -l (Join-Path $testDir 'cluster.log') -o "-h 127.0.0.1 -p $port" -w start
if ($LASTEXITCODE) { throw 'No se pudo arrancar el clúster independiente' }
$oldPassword = $env:PGPASSWORD
$env:PGPASSWORD = $secret
$psql = Join-Path $DirectorioBin 'psql.exe'
$connection = @('-h','127.0.0.1','-p',"$port",'-U','salepichanga_recovery_admin','-w')
$pg = $connection + @('-X','-q','-v','ON_ERROR_STOP=1')

function Invoke-Sql([string]$database, [string]$file) {
    & $psql @pg -d $database -f $file
    if ($LASTEXITCODE) { throw "Falló $file" }
}
function Save-Query([string]$database, [string]$file, [string]$destination, [string]$format) {
    & $psql @pg $format -d $database -f $file -o $destination
    if ($LASTEXITCODE) { throw "Falló captura $destination" }
}
function Read-Catalog([string]$file) {
    $map = @{}
    Import-Csv -LiteralPath $file | ForEach-Object { $map[$_.seccion]=$_.resultado }
    $map
}

try {
    $identity = & $psql @pg -At -d postgres -c "SELECT system_identifier || '|' || current_setting('port') || '|' || current_setting('data_directory') FROM pg_control_system()"
    if ($LASTEXITCODE -or -not $identity) { throw 'No se pudo identificar el destino' }
    $newId,$actualPort,$actualData = $identity.Split('|')
    if ($newId -eq $manifest.sistema_id -or $actualPort -ne "$port" -or
        (Resolve-Path -LiteralPath $actualData).Path -ne (Resolve-Path -LiteralPath $dataDir).Path) {
        throw 'El destino no es el clúster nuevo'
    }
    & $psql @pg -d postgres -c 'CREATE ROLE postgres NOLOGIN;'
    if ($LASTEXITCODE) { throw 'No se pudo provisionar el propietario histórico de base' }
    Invoke-Sql postgres (Join-Path $backupDir 'roles_c012.sql')

    $restoreClock = [Diagnostics.Stopwatch]::StartNew()
    & (Join-Path $DirectorioBin 'pg_restore.exe') @connection --create --exit-on-error -d postgres (Join-Path $backupDir 'salepichanga_C012.dump')
    if ($LASTEXITCODE) { throw 'La restauración completa falló' }
    $restoreMs = $restoreClock.ElapsedMilliseconds
    $baseName = 'salepichanga_db'
    $inventory = Join-Path $testDir 'inventario_restaurado.csv'
    $ops = Join-Path $testDir 'catalogo_operativo_restaurado.csv'
    $hashes = Join-Path $testDir 'huellas_restauradas.txt'
    $fingerprintSql = Join-Path $databaseDir 'tests/huella_datos_aislado.sql'
    Save-Query $baseName (Join-Path $databaseDir 'tests/etapa_a_diagnostico.sql') $inventory '--csv'
    Save-Query $baseName (Join-Path $PSScriptRoot 'catalogo_c012.sql') $ops '--csv'
    Save-Query $baseName $fingerprintSql $hashes '-At'
    if ((Get-FileHash -LiteralPath $hashes).Hash -cne (Get-FileHash -LiteralPath (Join-Path $backupDir 'huellas_origen.txt')).Hash) {
        throw 'Las huellas de los datos restaurados no coinciden'
    }
    if ((Get-FileHash -LiteralPath $ops).Hash -cne (Get-FileHash -LiteralPath (Join-Path $backupDir 'catalogo_operativo.csv')).Hash) {
        throw 'Diferen roles, configuración de base, secuencias o extensiones'
    }

    $source = Read-Catalog (Join-Path $backupDir 'inventario_origen.csv')
    $restored = Read-Catalog $inventory
    $keys = '02_conteos','05_columnas','07_indices','08_funciones','09_triggers','11_politicas_rls','13_privilegios_predeterminados','14_acceso_efectivo_app'
    foreach ($key in $keys) {
        if ($source[$key] -cne $restored[$key]) { throw "Difiere el inventario $key" }
    }
    $relationProps = 'tabla','propietario','rls','rls_forzado','acl','app_dml'
    $sourceTables = $source['04_tablas']|ConvertFrom-Json|Sort-Object tabla|Select-Object $relationProps|ConvertTo-Json -Compress -Depth 8
    $restoredTables = $restored['04_tablas']|ConvertFrom-Json|Sort-Object tabla|Select-Object $relationProps|ConvertTo-Json -Compress -Depth 8
    if ($sourceTables -cne $restoredTables) { throw 'Diferen los propietarios o ACL de tablas' }
    # pg_get_constraintdef puede reescribir el cast de un arreglo en CHECK al restaurar.
    function Compare-Constraints($catalog) {
        $catalog['06_restricciones'] | ConvertFrom-Json | Sort-Object tabla,nombre | ForEach-Object {
            $_.definicion = [regex]::Replace($_.definicion,
                '\(ARRAY\[(?<items>''[A-Z_]+''::character varying(?:, ''[A-Z_]+''::character varying)*)\]\)::text\[\]', {
                    param($match)
                    'ARRAY[' + (($match.Groups['items'].Value -split ', ' | ForEach-Object {'(' + $_ + ')::text'}) -join ', ') + ']'
                })
            $_ | ConvertTo-Json -Compress
        }
    }
    if (@(Compare-Object @(Compare-Constraints $source) @(Compare-Constraints $restored) -CaseSensitive).Count) {
        throw 'Diferen las restricciones después de normalizar casts conocidos'
    }
    Write-Output 'RECUPERACIÓN|DATOS-CATÁLOGO-ROLES-ACL|APROBADA'

    $suites = 'etapa_f_catalogo.sql','etapa_b_regresion_c001.sql','etapa_b_reprogramacion.sql','contexto_tecnico_c010.sql','consulta_c009.sql'
    foreach ($suite in $suites) {
        $body = [IO.File]::ReadAllText((Join-Path $databaseDir ('tests/' + $suite)))
        if (-not $body.Contains('7715991822231725152')) { throw "Suite sin guarda: $suite" }
        $adapted = Join-Path $testDir $suite
        $body.Replace('7715991822231725152',$newId) | Set-Content -LiteralPath $adapted -Encoding utf8
        & $psql @pg -d $baseName -v version_esperada=C012 -f $adapted
        if ($LASTEXITCODE) { throw "Falló la regresión $suite" }
        Write-Output "RECUPERACIÓN|$suite|APROBADA"
    }
    $again = Join-Path $testDir 'huellas_post_regresion.txt'
    Save-Query $baseName $fingerprintSql $again '-At'
    if ((Get-FileHash -LiteralPath $again).Hash -cne (Get-FileHash -LiteralPath $hashes).Hash) {
        throw 'La regresión dejó filas de prueba'
    }

    $cleanClock = [Diagnostics.Stopwatch]::StartNew()
    & $psql @pg -d postgres -c "CREATE DATABASE salepichanga_limpia OWNER postgres TEMPLATE template0 ENCODING 'UTF8' LOCALE_PROVIDER libc LOCALE 'Spanish_Chile.1252';"
    if ($LASTEXITCODE) { throw 'No se pudo crear la base limpia' }
    & $psql @pg -d salepichanga_limpia -v base_destino=salepichanga_limpia -f (Join-Path $databaseDir 'schema/instalar_c012.sql')
    if ($LASTEXITCODE) { throw 'Falló el punto de entrada de instalación limpia' }
    $cleanHashes = Join-Path $testDir 'huellas_limpia.txt'
    Save-Query salepichanga_limpia $fingerprintSql $cleanHashes '-At'
    $counts = @(Get-Content -LiteralPath $cleanHashes)
    if ($counts.Count -ne 12 -or @($counts | Where-Object {$_ -notmatch '^[a-z_]+\|0\|'}).Count) {
        throw 'La instalación limpia contiene datos o tablas inesperadas'
    }
    $schemaCheck = [IO.File]::ReadAllText((Join-Path $databaseDir 'tests/etapa_f_catalogo.sql'))
    $cleanCheck = Join-Path $testDir 'catalogo_limpio.sql'
    $schemaCheck.Replace('7715991822231725152',$newId).Replace("current_database() <> 'salepichanga_db'","current_database() <> 'salepichanga_limpia'") |
        Set-Content -LiteralPath $cleanCheck -Encoding utf8
    & $psql @pg -d salepichanga_limpia -v version_esperada=C012 -f $cleanCheck
    if ($LASTEXITCODE) { throw 'Falló el inventario C012 sobre la base limpia' }
    $cleanMs = $cleanClock.ElapsedMilliseconds
    $liveRows = (Get-Content -LiteralPath $hashes | ForEach-Object {[long]($_.Split('|')[1])} | Measure-Object -Sum).Sum
    $report = [ordered]@{restauracion_ms=$restoreMs;instalacion_limpia_ms=$cleanMs;ensayo_total_ms=$timer.ElapsedMilliseconds;
        tablas_restauradas=12;tablas_limpias=12;filas_restauradas=$liveRows;filas_limpias=0;regresiones=$suites;
        manifiesto_sha256_verificado=$true;origen_intacto=$true}
    $report | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $testDir 'verificacion.json') -Encoding utf8
    Write-Output "ENSAYO|$testDir"
    $report | ConvertTo-Json -Compress
} finally {
    if ($null -eq $oldPassword) { Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue } else { $env:PGPASSWORD=$oldPassword }
    & $ctl -D $dataDir -m fast -w stop
    if ($LASTEXITCODE) { throw 'El clúster aislado no se detuvo correctamente' }
}
