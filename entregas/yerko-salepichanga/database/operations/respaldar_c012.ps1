param(
    [string]$DirectorioPrivado = (Join-Path $env:LOCALAPPDATA 'SalePichanga'),
    [string]$DirectorioBin = 'C:\Program Files\PostgreSQL\18\bin'
)

$ErrorActionPreference = 'Stop'
$env:PGCLIENTENCODING = 'UTF8'
$databaseDir = Split-Path -Parent $PSScriptRoot
$psql = Join-Path $DirectorioBin 'psql.exe'
$dump = Join-Path $DirectorioBin 'pg_dump.exe'
$restore = Join-Path $DirectorioBin 'pg_restore.exe'
$options = @('-h','127.0.0.1','-p','5432','-U','postgres','-w','-d','salepichanga_db')
$root = (Resolve-Path -LiteralPath $DirectorioPrivado).Path
if ($root.StartsWith((Split-Path -Parent $databaseDir),[StringComparison]::OrdinalIgnoreCase)) {
    throw 'El respaldo debe quedar fuera del repositorio'
}
$id = & $psql @options -X -qAt -v ON_ERROR_STOP=1 -c "BEGIN READ ONLY; SELECT current_database() || '|' || system_identifier || '|' || current_setting('server_version') || '|' || (to_regprocedure('public.rechazar_escritura_repeatable_read()') IS NOT NULL)::text || '|' || (position('FOR UPDATE NOWAIT' in pg_get_functiondef('public.validar_cupo_inscripcion()'::regprocedure))>0)::text FROM pg_control_system(); ROLLBACK;"
if ($LASTEXITCODE -or $id -notmatch '^salepichanga_db\|7694056213889544028\|18\.[^|]+\|true\|true$') {
    throw 'Destino o versión de migración inesperados'
}
$toolVersion = & $dump --version
if ($LASTEXITCODE -or $toolVersion -notmatch '\b18\.') { throw 'Se requiere pg_dump 18' }
$timer = [Diagnostics.Stopwatch]::StartNew()
$out = Join-Path $root ('C012_' + (Get-Date -Format 'yyyyMMdd_HHmmss') + '_' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $out
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
& icacls.exe $out /inheritance:r /grant:r ("*" + $sid + ':(OI)(CI)(F)') | Out-Null
if ($LASTEXITCODE) { throw 'No fue posible proteger el directorio de respaldo' }

function Save-Fingerprints([string]$destination) {
    & $psql @options -X -qAt -v ON_ERROR_STOP=1 -f (Join-Path $databaseDir 'tests/huella_datos_aislado.sql') -o $destination
    if ($LASTEXITCODE -or @(Get-Content -LiteralPath $destination).Count -ne 12) { throw 'Huella incompleta' }
}
$before = Join-Path $out 'huellas_origen.txt'
$after = Join-Path $out 'huellas_origen_final.txt'
Save-Fingerprints $before
$full = Join-Path $out 'salepichanga_C012.dump'
$schema = Join-Path $out 'esquema_C012.sql'
$dumpTimer = [Diagnostics.Stopwatch]::StartNew()
& $dump @options -Fc --create --lock-wait-timeout=5s -f $full
if ($LASTEXITCODE) { throw 'Falló el respaldo completo' }
$fullMs = $dumpTimer.ElapsedMilliseconds
& $dump @options --schema-only --lock-wait-timeout=5s -f $schema
if ($LASTEXITCODE) { throw 'Falló el respaldo de esquema' }
& $restore --list $full | Set-Content -LiteralPath (Join-Path $out 'catalogo.txt') -Encoding utf8
if ($LASTEXITCODE) { throw 'El catálogo del respaldo es inválido' }
& $psql @options -X -q --csv -v ON_ERROR_STOP=1 -f (Join-Path $databaseDir 'tests/etapa_a_diagnostico.sql') -o (Join-Path $out 'inventario_origen.csv')
if ($LASTEXITCODE) { throw 'No se pudo capturar el inventario' }
& $psql @options -X -q --csv -v ON_ERROR_STOP=1 -f (Join-Path $PSScriptRoot 'catalogo_c012.sql') -o (Join-Path $out 'catalogo_operativo.csv')
if ($LASTEXITCODE) { throw 'No se pudo capturar el catálogo operativo' }
Copy-Item -LiteralPath (Join-Path $databaseDir 'schema/roles_c012.sql') -Destination (Join-Path $out 'roles_c012.sql')
Save-Fingerprints $after
if ((Get-FileHash -LiteralPath $before).Hash -cne (Get-FileHash -LiteralPath $after).Hash) {
    throw 'Los datos cambiaron durante la captura; no se genera manifiesto válido'
}
$files = Get-ChildItem -LiteralPath $out -File | Sort-Object Name | ForEach-Object {
    [ordered]@{nombre=$_.Name;bytes=$_.Length;sha256=(Get-FileHash -LiteralPath $_.FullName).Hash}
}
$manifest = [ordered]@{
    fecha=(Get-Date -Format o); migracion='C012'; origen=$id.Split('|')[0]; sistema_id=$id.Split('|')[1]
    version=$id.Split('|')[2]; pg_dump=$toolVersion; formato='Custom + DDL SQL UTF-8'
    respaldo_completo_ms=$fullMs; captura_total_ms=$timer.ElapsedMilliseconds
    roles='Roles aplicativos seleccionados, sin credenciales. Los roles administrativos se provisionan en destino.'
    estado='generado_pendiente_de_ensayo'; archivos=@($files)
}
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $out 'manifiesto.json') -Encoding utf8
Write-Output $out
