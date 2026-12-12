param([switch]$Verificar)
$ErrorActionPreference = 'Stop'
$db = Split-Path -Parent $PSScriptRoot
$root = Split-Path -Parent $db
$manifest = Join-Path $db 'releases/v1.0.0-rc.1.sha256'
$files = @(Get-Item -LiteralPath (Join-Path $root 'README.md'),(Join-Path $root 'CHANGELOG.md')) +
    @(Get-ChildItem -LiteralPath $db -File -Recurse | Where-Object Extension -in '.sql','.ps1','.csv','.json','.md','.mmd')
$lines = @($files | Sort-Object FullName | ForEach-Object {
    $rel = [IO.Path]::GetRelativePath($root,$_.FullName).Replace('\','/')
    $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $rel"
})
if ($Verificar) {
    $published = @(Get-Content -LiteralPath $manifest)
    if ($published.Count -ne $lines.Count -or @(Compare-Object $published $lines -CaseSensitive -SyncWindow 0).Count) {
        throw 'El conjunto de archivos o los hashes de la candidata cambiaron'
    }
    Write-Output "Verificados $($lines.Count) archivos de la candidata."
} else {
    [IO.File]::WriteAllLines($manifest,$lines,[Text.UTF8Encoding]::new($false))
}
