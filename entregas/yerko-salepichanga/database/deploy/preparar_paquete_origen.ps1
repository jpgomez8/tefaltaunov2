param(
    [Parameter(Mandatory)][string]$DirectorioSalida,
    [switch]$EnsayoAislado
)

# Genera archivos para revisión. No se conecta a PostgreSQL.
$ErrorActionPreference = 'Stop'
$dbDir = Split-Path -Parent $PSScriptRoot
$isolatedId = '7715991822231725152'
$sourceId = '7694056213889544028'
$targetId = if ($EnsayoAislado) { $isolatedId } else { $sourceId }
$ordered = @('C002_grupo_1.sql','C003_grupo_2.sql','C004_reprogramacion.sql','C005_acl_funciones_nuevas.sql')
$reversed = @($ordered)
[array]::Reverse($reversed)
$packages = @{
    aplicar = @{ Folder = 'migrations'; Files = $ordered }
    revertir = @{ Folder = 'rollback'; Files = $reversed }
}

foreach ($operation in @('aplicar', 'revertir')) {
    $set = $packages[$operation]
    $parts = foreach ($file in $set.Files) {
        $path = Join-Path (Join-Path $dbDir $set.Folder) $file
        $sql = [IO.File]::ReadAllText($path).Replace(([string][char]13 + [char]10), [string][char]10)
        if ([regex]::Matches($sql, $isolatedId).Count -ne 1 -or
            $sql -notmatch '(?m)^BEGIN;$' -or $sql -notmatch '(?m)^COMMIT;$') {
            throw "La plantilla $file no tiene las guardas esperadas"
        }
        $body = $sql.Replace($isolatedId, $targetId) -replace '(?m)^\\set ON_ERROR_STOP on\s*$', ''
        $body = $body -replace '(?m)^(BEGIN|COMMIT);\s*$', ''
        if (-not $EnsayoAislado) {
            $body = $body.Replace('Se requiere el clúster aislado de la Etapa A', 'Se requiere el clúster original de SalePichanga')
            $body = $body.Replace('Se requiere C004 en el clúster aislado', 'Se requiere C004 en el clúster original')
        }
        "-- Plantilla: $($set.Folder)/$file" + [Environment]::NewLine + $body.Trim()
    }
    $prefix = @'
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL search_path = pg_catalog;
DO $deploy$
BEGIN
    IF current_database() <> 'salepichanga_db'
       OR current_user <> 'postgres'
       OR current_setting('server_version_num')::integer / 10000 <> 18
       OR (SELECT system_identifier FROM pg_control_system()) <> 7694056213889544028 THEN
        RAISE EXCEPTION 'Destino de despliegue no autorizado';
    END IF;
END;
$deploy$;
'@
    if ($EnsayoAislado) {
        $prefix = $prefix.Replace($sourceId, $isolatedId).Replace("'postgres'", "'salepichanga_restore_admin'")
    }
    $destination = Join-Path $DirectorioSalida ("salepichanga_${operation}_C002_C005.sql")
    $contents = $prefix + [Environment]::NewLine + ($parts -join ([Environment]::NewLine * 2)) +
        [Environment]::NewLine + 'COMMIT;' + [Environment]::NewLine
    $stream = [IO.File]::Open($destination, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try {
        $bytes = [Text.UTF8Encoding]::new($false).GetBytes($contents)
        $stream.Write($bytes, 0, $bytes.Length)
    } finally {
        $stream.Dispose()
    }
    Get-FileHash -LiteralPath $destination
}
