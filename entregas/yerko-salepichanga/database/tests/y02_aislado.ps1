param([switch]$Y03,[switch]$Y04,[switch]$JP01,[switch]$JP02)
if ($JP02) { $JP01 = $true }
if ($JP01) { $Y04 = $true }
if ($Y04) { $Y03 = $true }
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$name = 'salepichanga-y02-' + [Guid]::NewGuid().ToString('N').Substring(0,12)
$label = 'salepichanga.scope=y02-isolated'
$credentialNames = @('POSTGRES_PASSWORD','DATABASE_RUNTIME_URL','DATABASE_AUTH_URL','AUTH_ORIGIN','AUTH_CSRF_KEY','Y02_ISOLATED','Y03_ISOLATED','Y04_ISOLATED','JP01_ISOLATED','JP02_ISOLATED','DATABASE_FIXTURE_URL','NODE_ENV')
$previous = @{}
foreach ($key in $credentialNames) { $previous[$key] = [Environment]::GetEnvironmentVariable($key,'Process') }

function Invoke-DatabaseFile([string]$path) {
    Get-Content -Raw -LiteralPath $path | docker exec -i $name psql -Xq -v ON_ERROR_STOP=1 -U postgres -d salepichanga_db
    if ($LASTEXITCODE) { throw "Falló $path en el contenedor de Y02" }
}

function Get-DatabaseHash([string]$mode, [switch]$PublicOnly) {
    $lines = if ($PublicOnly) {
        docker exec $name pg_dump -U postgres -d salepichanga_db $mode --restrict-key=SPY02Schema --schema=public
    } else {
        docker exec $name pg_dump -U postgres -d salepichanga_db $mode --restrict-key=SPY02Schema
    }
    if ($LASTEXITCODE) { throw "No se obtuvo huella $mode" }
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))))
}

Push-Location $project
try {
    if (docker ps -a --filter "name=^/$name$" --format '{{.Names}}') { throw 'Colisión de nombre del contenedor' }
    $env:POSTGRES_PASSWORD = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
    docker run --detach --name $name --label $label --tmpfs /var/lib/postgresql --publish '127.0.0.1::5432' --env POSTGRES_PASSWORD --env POSTGRES_DB=salepichanga_db --env 'POSTGRES_INITDB_ARGS=--encoding=UTF8 --auth-host=scram-sha-256' --mount "type=bind,source=$project\database\schema,target=/workspace/schema,readonly" postgres:18.6 | Out-Null
    if ($LASTEXITCODE) { throw 'No se inició el contenedor aislado' }
    Remove-Item Env:POSTGRES_PASSWORD
    $portMapping = docker port $name 5432
    if ($portMapping -notmatch '^127\.0\.0\.1:(\d+)$') { throw 'Puerto aislado inesperado' }
    $port = [int]$Matches[1]
    if ($port -in 5432,5436) { throw 'El puerto coincide con un destino persistente' }
    for ($attempt = 0; $attempt -lt 40; $attempt++) {
        docker exec $name pg_isready -h 127.0.0.1 -U postgres -d salepichanga_db *> $null
        if (!$LASTEXITCODE) { break }
        Start-Sleep -Milliseconds 500
    }
    if ($LASTEXITCODE) { throw 'PostgreSQL aislado no está preparado' }
    docker exec $name psql -Xq -v ON_ERROR_STOP=1 -U postgres -d salepichanga_db -f /workspace/schema/roles_c012.sql -f /workspace/schema/instalar_c012.sql
    if ($LASTEXITCODE) { throw 'No se instaló C012 en el aislado' }

    $baseline = Get-DatabaseHash '--schema-only'
    $migration = 'database/migrations/C013_autenticacion_sesiones.sql'
    $rollback = 'database/rollback/C013_autenticacion_sesiones.sql'
    Invoke-DatabaseFile $migration
    $installed = Get-DatabaseHash '--schema-only'
    $appSecret = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
    $authSecret = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
    @"
SET password_encryption = 'scram-sha-256';
ALTER ROLE comunidad_deportiva_app PASSWORD '$appSecret';
ALTER ROLE salepichanga_auth_gateway PASSWORD '$authSecret';
"@ | docker exec -i $name psql -Xq -v ON_ERROR_STOP=1 -U postgres -d salepichanga_db
    if ($LASTEXITCODE) { throw 'No se aprovisionaron roles aislados' }
    $env:NODE_ENV = 'test'
    $env:DATABASE_RUNTIME_URL = "postgresql://comunidad_deportiva_app:${appSecret}@127.0.0.1:${port}/salepichanga_db"
    $env:DATABASE_AUTH_URL = "postgresql://salepichanga_auth_gateway:${authSecret}@127.0.0.1:${port}/salepichanga_db"
    $env:AUTH_ORIGIN = 'http://127.0.0.1:4000'
    $env:AUTH_CSRF_KEY = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
    $env:Y02_ISOLATED = '1'
    if ($Y03) {
        $env:Y03_ISOLATED = '1'
        $y03Migration = 'database/migrations/C014_catalogos_encuentros.sql'
        $y03Rollback = 'database/rollback/C014_catalogos_encuentros.sql'
        Invoke-DatabaseFile $y03Migration
        $y03Installed = Get-DatabaseHash '--schema-only'
        Invoke-DatabaseFile 'database/tests/y03_fixtures.sql'
    } else {
        Remove-Item Env:Y03_ISOLATED -ErrorAction SilentlyContinue
    }
    if ($Y04) {
        $env:Y04_ISOLATED = '1'
        $y04Migration = 'database/migrations/C015_postulaciones.sql'
        $y04Rollback = 'database/rollback/C015_postulaciones.sql'
        Invoke-DatabaseFile $y04Migration
        $y04Installed = Get-DatabaseHash '--schema-only'
    } else {
        Remove-Item Env:Y04_ISOLATED -ErrorAction SilentlyContinue
    }
    if ($JP01) {
        $env:JP01_ISOLATED = '1'
        $fixtureSecret=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
        "ALTER ROLE postgres PASSWORD '$fixtureSecret'" | docker exec -i $name psql -Xq -v ON_ERROR_STOP=1 -U postgres -d salepichanga_db
        if ($LASTEXITCODE) { throw 'No se preparó la conexión para fixtures JP01' }
        $env:DATABASE_FIXTURE_URL = "postgresql://postgres:${fixtureSecret}@127.0.0.1:${port}/salepichanga_db"
        Invoke-DatabaseFile 'database/migrations/C016_asistencias_historial.sql'
        $jp01Installed = Get-DatabaseHash '--schema-only'
    } else { Remove-Item Env:JP01_ISOLATED -ErrorAction SilentlyContinue }
    if ($JP02) {
        $env:JP02_ISOLATED='1'
        Invoke-DatabaseFile 'database/migrations/C017_incidentes_replicas.sql'
    } else { Remove-Item Env:JP02_ISOLATED -ErrorAction SilentlyContinue }
    npm run test:integration
    if ($LASTEXITCODE) { throw 'Falló la integración Y02' }
    if ($JP02) {
        Invoke-DatabaseFile 'database/tests/jp02_rollback_replicas.sql'
        Invoke-DatabaseFile 'database/rollback/C017_incidentes_replicas.sql'
        Invoke-DatabaseFile 'database/migrations/C017_incidentes_replicas.sql'
        Invoke-DatabaseFile 'database/rollback/C017_incidentes_replicas.sql'
    }
    if ($JP01) {
        $jp01Data = Get-DatabaseHash '--data-only' -PublicOnly
        Invoke-DatabaseFile 'database/rollback/C016_asistencias_historial.sql'
        if ((Get-DatabaseHash '--schema-only') -ne $y04Installed -or (Get-DatabaseHash '--data-only' -PublicOnly) -ne $jp01Data) { throw 'Reversión C016 inconsistente' }
        Invoke-DatabaseFile 'database/migrations/C016_asistencias_historial.sql'
        if ((Get-DatabaseHash '--schema-only') -ne $jp01Installed -or (Get-DatabaseHash '--data-only' -PublicOnly) -ne $jp01Data) { throw 'Reaplicación C016 inconsistente' }
        Invoke-DatabaseFile 'database/rollback/C016_asistencias_historial.sql'
        'C016: reversión y reaplicación verificadas'
    }
    Invoke-DatabaseFile 'database/tests/y02_evidencia.sql'
    if ($Y03) {
        Invoke-DatabaseFile 'database/tests/y03_evidencia.sql'
        if ($Y04) {
            Invoke-DatabaseFile 'database/tests/y04_evidencia.sql'
            $y04Data = Get-DatabaseHash '--data-only' -PublicOnly
            Invoke-DatabaseFile $y04Rollback
            if ((Get-DatabaseHash '--schema-only') -ne $y03Installed -or (Get-DatabaseHash '--data-only' -PublicOnly) -ne $y04Data) {
                throw 'La reversión C015 no conservó C014 o sus datos'
            }
            Invoke-DatabaseFile $y04Migration
            if ((Get-DatabaseHash '--schema-only') -ne $y04Installed -or (Get-DatabaseHash '--data-only' -PublicOnly) -ne $y04Data) {
                throw 'La reaplicación C015 no conservó esquema o datos'
            }
            "C015 aplicada y reaplicada: $y04Installed"
            Invoke-DatabaseFile $y04Rollback
        }
        $y03Data = Get-DatabaseHash '--data-only' -PublicOnly
        Invoke-DatabaseFile $y03Rollback
        if ((Get-DatabaseHash '--schema-only') -ne $installed -or (Get-DatabaseHash '--data-only' -PublicOnly) -ne $y03Data) {
            throw 'La reversión C014 no conservó C013 o sus datos'
        }
        Invoke-DatabaseFile $y03Migration
        if ((Get-DatabaseHash '--schema-only') -ne $y03Installed -or (Get-DatabaseHash '--data-only' -PublicOnly) -ne $y03Data) {
            throw 'La reaplicación C014 no conservó esquema o datos'
        }
        "C014 aplicada y reaplicada: $y03Installed"
        Invoke-DatabaseFile $y03Rollback
    }
    $data = Get-DatabaseHash '--data-only'
    Invoke-DatabaseFile $rollback
    if ((Get-DatabaseHash '--schema-only') -ne $baseline -or (Get-DatabaseHash '--data-only') -ne $data) {
        throw 'La reversión no conservó C012 y los datos'
    }
    Invoke-DatabaseFile $migration
    if ((Get-DatabaseHash '--schema-only') -ne $installed -or (Get-DatabaseHash '--data-only') -ne $data) {
        throw 'La reaplicación no conservó C013 y los datos'
    }
    "C012 original y tras reversión: $baseline"
    "C013 aplicada y reaplicada: $installed"
    'Datos de prueba intactos en reversión y reaplicación'
} finally {
    foreach ($key in $credentialNames) { [Environment]::SetEnvironmentVariable($key,$previous[$key],'Process') }
    if ((docker inspect --format '{{index .Config.Labels "salepichanga.scope"}}' $name 2>$null) -eq 'y02-isolated') {
        docker stop $name | Out-Null
        docker rm $name | Out-Null
    }
    Pop-Location
}
