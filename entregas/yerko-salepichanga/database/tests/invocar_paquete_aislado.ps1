param(
    [Parameter(Mandatory)]
    [string]$DirectorioEvidencia,
    [string]$DirectorioBin = 'C:\Program Files\PostgreSQL\18\bin',
    [switch]$ValidarPaqueteAplicado,
    [switch]$CerrarReprogramacion,
    [switch]$ValidarConcurrencia,
    [switch]$CerrarAcl,
    [switch]$ValidarMatriz,
    [switch]$ValidarEnsamblado,
    [switch]$ValidarC006,
    [switch]$ValidarC007,
    [switch]$ValidarIntegridadDE,
    [switch]$ValidarPaqueteDE,
    [string]$RespaldoC005,
    [switch]$ValidarC008,
    [switch]$ValidarC009,
    [string]$RespaldoC007,
    [switch]$ValidarC010,
    [string]$RespaldoC009,
    [switch]$ValidarFGH,
    [switch]$SoloRendimiento,
    [switch]$ValidarC011,
    [string]$RespaldoC010,
    [switch]$ValidarPaqueteG,
    [switch]$ValidarAsistenciasG,
    [switch]$ValidarCierreG,
    [switch]$CierrePrompt04,
    [switch]$CompararRendimientoC012
)

$ErrorActionPreference = 'Stop'
$data = Join-Path $DirectorioEvidencia 'cluster'
$control = & (Join-Path $DirectorioBin 'pg_controldata.exe') $data
if ($LASTEXITCODE -or -not ($control -match 'Database system identifier:\s+7715991822231725152') -or
    -not ($control -match 'Database cluster state:\s+shut down$')) {
    throw 'Identidad o estado del clúster aislado inesperados'
}

$secret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
$privateLog = Join-Path $DirectorioEvidencia ('bootstrap_' + [guid]::NewGuid().ToString('N') + '.tmp')
try {
    "ALTER ROLE salepichanga_restore_admin PASSWORD '$secret';" |
        & (Join-Path $DirectorioBin 'postgres.exe') --single -D $data postgres *> $privateLog
    if ($LASTEXITCODE -or (Select-String -LiteralPath $privateLog -Pattern 'ERROR:|FATAL:|PANIC:' -Quiet)) {
        throw 'Falló el acceso al clúster aislado'
    }
} finally {
    if (Test-Path -LiteralPath $privateLog) { Remove-Item -LiteralPath $privateLog }
}

$socket = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$socket.Start()
$port = $socket.LocalEndpoint.Port
$socket.Stop()
$pgCtl = Join-Path $DirectorioBin 'pg_ctl.exe'
& $pgCtl -D $data -l (Join-Path $DirectorioEvidencia 'cluster.log') -o "-h 127.0.0.1 -p $port" -w start
if ($LASTEXITCODE) { throw 'No arrancó el clúster aislado' }

$pg = @('-X', '-q', '-w', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', "$port",
        '-U', 'salepichanga_restore_admin', '-d', 'salepichanga_db')
$psql = Join-Path $DirectorioBin 'psql.exe'
$databaseDir = Split-Path -Parent $PSScriptRoot
function Invoke-SqlFile([string]$file) {
    & $psql @pg -f (Join-Path $databaseDir $file)
    if ($LASTEXITCODE) { throw "Falló $file" }
}

function Get-DataFingerprint {
    $result = & $psql @pg -At -f (Join-Path $PSScriptRoot 'huella_datos_aislado.sql')
    if ($LASTEXITCODE -or @($result).Count -notin 10, 12) { throw 'Falló la huella de datos' }
    $result -join [Environment]::NewLine
}

$phase = 'conexion'
try {
    $env:PGPASSWORD = $secret
    $env:PGCLIENTENCODING = 'UTF8'
    $identity = & $psql @pg -Atc 'SELECT system_identifier FROM pg_control_system()'
    if ($LASTEXITCODE -or $identity -ne '7715991822231725152') { throw 'Destino SQL incorrecto' }
    $baseline = Get-DataFingerprint

    if ($CompararRendimientoC012) {
        $phase = 'comparación reproducible C010-C012'
        & (Join-Path $PSScriptRoot 'comparar_c010_c012.ps1') -Psql $psql -Puerto $port -DirectorioEvidencia $DirectorioEvidencia
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella de la base aislada' }
        Write-Output 'COMPARATIVO|HUELLAS-Y-LIMPIEZA|APROBADA'
        return
    }

    if ($CierrePrompt04) {
        $phase = 'cierre Prompt 04'
        & (Join-Path $PSScriptRoot 'comparar_c010_c012.ps1') -Psql $psql -Puerto $port -DirectorioEvidencia $DirectorioEvidencia
        $assembly = Join-Path $DirectorioEvidencia ('cierre_fgh_' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $assembly
        $null = & (Join-Path $databaseDir 'deploy/preparar_paquete_de.ps1') -DirectorioSalida $assembly -EnsayoAislado -Concurrencia
        $apply = Join-Path $assembly 'salepichanga_aplicar_C011_C012.sql'
        $undo = Join-Path $assembly 'salepichanga_revertir_C011_C012.sql'
        & $psql @pg -f $apply
        if ($LASTEXITCODE) { throw 'No se pudo igualar a C012 para la regresión final' }
        try {
            $suites = @('etapa_f_catalogo.sql','etapa_b_matriz_cierre.sql','etapa_b_regresion_c001.sql',
                        'etapa_b_regresion_operaciones.sql','etapa_b_regresion_reglas.sql',
                        'etapa_b_regresion_adicional.sql','etapa_b_reprogramacion.sql','etapa_e_referencias.sql',
                        'contexto_tecnico_c010.sql','consulta_c009.sql','propietario_c007.sql')
            foreach ($suite in $suites) {
                Write-Output "C012|$suite|INICIO"
                & $psql @pg -v version_esperada=C012 -f (Join-Path $PSScriptRoot $suite)
                if ($LASTEXITCODE) { throw "Regresión C012 fallida: $suite" }
                Write-Output "C012|$suite|APROBADA"
            }
            $secretApp = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
            $credential = ConvertTo-SecureString $secretApp -AsPlainText -Force
            try {
                "SET log_statement='none'; ALTER ROLE comunidad_deportiva_app PASSWORD '$secretApp';" | & $psql @pg 2>$null
                if ($LASTEXITCODE) { throw 'No se habilitó el login aislado para la regresión' }
                & (Join-Path $PSScriptRoot 'permisos_c006.ps1') -Psql $psql -Puerto $port -Fase 'C012' -Credencial $credential
            } finally {
                $credential.Dispose()
                Remove-Variable secretApp -ErrorAction SilentlyContinue
                & $psql @pg -c 'ALTER ROLE comunidad_deportiva_app PASSWORD NULL;' | Out-Null
            }
        } finally {
            & $psql @pg -f $undo
            if ($LASTEXITCODE) { throw 'No se pudo retornar la copia aislada a C010' }
        }
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella de la copia aislada' }
        Write-Output 'CIERRE04|HUELLAS-Y-LIMPIEZA|APROBADA'
        return
    }

    if ($ValidarAsistenciasG -or $ValidarCierreG) {
        $phase = 'cierre de concurrencia de asistencias'
        $assemblyDir = Join-Path $DirectorioEvidencia ('asistencia_G_' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $assemblyDir
        $null = & (Join-Path $databaseDir 'deploy/preparar_paquete_de.ps1') -DirectorioSalida $assemblyDir -EnsayoAislado -Concurrencia
        $apply = Join-Path $assemblyDir 'salepichanga_aplicar_C011_C012.sql'
        $undo = Join-Path $assemblyDir 'salepichanga_revertir_C011_C012.sql'
        & $psql @pg -f $apply
        if ($LASTEXITCODE) { throw 'No se pudo igualar la copia de trabajo a C012' }
        try {
            $events = if ($ValidarCierreG) {
                @(& (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port -SoloCierreG)
            } else {
                @(& (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port -SoloAsistencias)
            }
            $expectedEvents = if ($ValidarCierreG) {10} else {5}
            $events | Write-Output
            if (@($events -match '^CONCURRENCIA\|').Count -ne $expectedEvents -or
                @($events -match '\|(FALLIDA|INSTRUMENTAL)\|').Count) { throw 'La verificación de asistencias no concluyó' }
        } finally {
            & $psql @pg -f $undo
            if ($LASTEXITCODE) { throw 'No se pudo devolver la copia a C010' }
        }
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella al probar asistencias' }
        Write-Output 'ASISTENCIAS|HUELLAS-Y-LIMPIEZA|APROBADA'
        return
    }

    if ($ValidarPaqueteG) {
        $phase = 'paquete G'
        $bundle = Join-Path $DirectorioEvidencia ('ensamble_G_' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $bundle
        $null = & (Join-Path $databaseDir 'deploy/preparar_paquete_de.ps1') -DirectorioSalida $bundle -EnsayoAislado -Concurrencia
        $apply = Join-Path $bundle 'salepichanga_aplicar_C011_C012.sql'
        $undo = Join-Path $bundle 'salepichanga_revertir_C011_C012.sql'
        & $psql @pg -f $apply
        if ($LASTEXITCODE) { throw 'Falló la aplicación consolidada de G' }
        try {
            Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
            Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
            $proof = & (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port -Aislamientos -VerificarC011 -VerificarC012
            $proof | Write-Output
            if (-not ($proof -match '^CONCURRENCIA\|ultima_rr\|0A000\|.+\|APROBADA\|') -or
                -not ($proof -match '^CONCURRENCIA\|orden_dml\|55P03\|.+\|APROBADA\|') -or
                ($proof -match '\|(FALLIDA|INSTRUMENTAL|RIESGO_CONFIRMADO)\|')) { throw 'La regresión concurrente del paquete falló' }
        } finally {
            & $psql @pg -f $undo
            if ($LASTEXITCODE) { throw 'Falló la reversión del paquete G' }
        }
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella histórica bajo el paquete G' }
        Write-Output 'PAQUETE-G|APLICACIÓN-REVERSIÓN-HUELLAS|APROBADA'
        & $psql @pg -f $apply
        if ($LASTEXITCODE) { throw 'Falló la reaplicación del paquete G' }
        try {
            Invoke-SqlFile 'tests/etapa_b_regresion_c001.sql'
        } finally {
            & $psql @pg -f $undo
            if ($LASTEXITCODE) { throw 'Falló el retorno a C010' }
        }
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella después de reaplicar y revertir' }
        Write-Output 'PAQUETE-G|REAPLICACIÓN-Y-REGRESO-A-C010|APROBADA'
        return
    }

    if ($ValidarC011) {
        $phase = 'aislamiento C011'
        Invoke-SqlFile 'migrations/C011_aislamiento_escrituras.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
        Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
        Invoke-SqlFile 'rollback/C011_aislamiento_escrituras.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'C011 cambió la huella tras revertir' }
        Write-Output 'C011|REVERSIÓN|APROBADA'
        Invoke-SqlFile 'migrations/C011_aislamiento_escrituras.sql'
        try {
            $comprobaciones = & (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port -Aislamientos -VerificarC011
            $comprobaciones | Write-Output
            if (-not ($comprobaciones -match '^CONCURRENCIA\|ultima_rr\|0A000\|.+\|APROBADA\|' ) -or
                ($comprobaciones -match '\|(FALLIDA|INSTRUMENTAL)\|')) { throw 'La comprobación concurrente de C011 falló' }
        } finally {
            Invoke-SqlFile 'rollback/C011_aislamiento_escrituras.sql'
        }
        if ((Get-DataFingerprint) -cne $baseline) { throw 'C011 cambió la huella tras reaplicar' }
        Write-Output 'C011|HISTORIA-Y-REGRESO-A-C010|APROBADA'
        return
    }

    if ($ValidarFGH) {
        $phase = 'suite F-G-H'
        $originCatalog = Join-Path $DirectorioEvidencia 'deploy_C010_post_d1b13b3ff1dc4d31b85a26d14dd77ad4.csv'
        $isolatedCatalog = Join-Path $DirectorioEvidencia ('fgh_catalogo_'+[guid]::NewGuid().ToString('N')+'.csv')
        & $psql @pg --csv -f (Join-Path $PSScriptRoot 'etapa_a_diagnostico.sql') -o $isolatedCatalog
        if ($LASTEXITCODE) { throw 'No se pudo verificar el catálogo aislado C010' }
        $origin = @{}; $copy = @{}
        Import-Csv -LiteralPath $originCatalog | ForEach-Object {$origin[$_.seccion]=$_.resultado}
        Import-Csv -LiteralPath $isolatedCatalog | ForEach-Object {$copy[$_.seccion]=$_.resultado}
        foreach ($key in '02_conteos','07_indices','09_triggers','14_acceso_efectivo_app') {
            if ($origin[$key] -cne $copy[$key]) { throw "Versión aislada distinta en $key" }
        }
        # Las reversiones aisladas dejan huecos en attnum. Se compara el orden visible.
        $columnProps = 'tabla','columna','tipo','not_null','identidad','generada','expresion','acl'
        $col1 = $origin['05_columnas']|ConvertFrom-Json|Sort-Object tabla,posicion|Select-Object $columnProps|ConvertTo-Json -Compress
        $col2 = $copy['05_columnas']|ConvertFrom-Json|Sort-Object tabla,posicion|Select-Object $columnProps|ConvertTo-Json -Compress
        if ($col1 -cne $col2) { throw 'Columnas visibles distintas de C010 en origen' }
        $props = 'firma','definicion','propietario','security_definer','app_execute'
        $f1 = $origin['08_funciones'] | ConvertFrom-Json | Sort-Object firma | Select-Object $props | ConvertTo-Json -Compress
        $f2 = $copy['08_funciones'] | ConvertFrom-Json | Sort-Object firma | Select-Object $props | ConvertTo-Json -Compress
        if ($f1 -cne $f2) { throw 'Definiciones de funciones distintas de C010 en origen' }
        Write-Output 'BASE|C010|APROBADA'
        $unsafeConcurrency = $false
        if (-not $SoloRendimiento) {
            $runLog = Join-Path $DirectorioEvidencia ('fgh_resultados_'+[guid]::NewGuid().ToString('N')+'.txt')
            "EVIDENCIA-FG|$runLog"
            $suites = @('etapa_f_catalogo.sql','etapa_b_matriz_cierre.sql','etapa_b_regresion_c001.sql',
                        'etapa_b_regresion_operaciones.sql','etapa_b_regresion_reglas.sql',
                        'etapa_b_regresion_adicional.sql','etapa_b_reprogramacion.sql','etapa_e_referencias.sql',
                        'contexto_tecnico_c010.sql','consulta_c009.sql','propietario_c007.sql')
            foreach ($suite in $suites) {
                $timer = [Diagnostics.Stopwatch]::StartNew()
                Write-Output "SUITE|$suite|INICIO"
                $suiteOutput = @(& $psql @pg -f (Join-Path $PSScriptRoot $suite) 2>&1)
                $suiteExit = $LASTEXITCODE
                @("SUITE|$suite|INICIO") + $suiteOutput | Add-Content -LiteralPath $runLog -Encoding utf8
                if ($suiteExit) { throw "Falló $suite; consultar evidencia privada" }
                $suiteOutput | Write-Output
                $line = "SUITE|$suite|APROBADA|$($timer.ElapsedMilliseconds)"
                $line | Add-Content -LiteralPath $runLog -Encoding utf8
                Write-Output $line
            }
            $fghSecret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
            $fghCredential = ConvertTo-SecureString $fghSecret -AsPlainText -Force
            try {
                "SET log_statement='none'; ALTER ROLE comunidad_deportiva_app PASSWORD '$fghSecret';" | & $psql @pg 2>$null
                if ($LASTEXITCODE) { throw 'No se habilitó el LOGIN aislado de regresión' }
                $permissions = & (Join-Path $PSScriptRoot 'permisos_c006.ps1') -Psql $psql -Puerto $port -Fase 'FGH' -Credencial $fghCredential
                $permissions | Add-Content -LiteralPath $runLog -Encoding utf8
                $permissions | Write-Output
            } finally {
                $fghCredential.Dispose()
                Remove-Variable fghSecret -ErrorAction SilentlyContinue
                & $psql @pg -c 'ALTER ROLE comunidad_deportiva_app PASSWORD NULL;' | Out-Null
            }
            $concurrency = & (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port -Aislamientos
            $concurrency | Add-Content -LiteralPath $runLog -Encoding utf8
            $concurrency | Write-Output
            $unsafeConcurrency = [bool]($concurrency -match '\|(FALLIDA|RIESGO_CONFIRMADO|INSTRUMENTAL)\|')
        }
        & (Join-Path $PSScriptRoot 'rendimiento_fgh.ps1') -Psql $psql -Puerto $port -DirectorioEvidencia $DirectorioEvidencia
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella de la base de ensayo' }
        Write-Output 'HISTORIA|FGH|IGUAL'
        if ($unsafeConcurrency) { throw 'La regresión detectó riesgos o fallos de instrumentación concurrente; consultar evidencia' }
        return
    }
    if ($RespaldoC009 -or $RespaldoC010) {
        $version = if ($RespaldoC010) {'C010'} else {'C009'}
        $backupRoot = if ($RespaldoC010) {$RespaldoC010} else {$RespaldoC009}
        $phase = "recuperación $version"
        $archives = @(Import-Csv (Join-Path $backupRoot 'sha256.csv'))
        if ($archives.Count -ne 2 -or @($archives | Where-Object {
                (Get-FileHash -LiteralPath $_.Path).Hash -cne $_.Hash
            }).Count) { throw "El respaldo $version difiere de sus sumas" }
        $recoveryDb = 'fgh_rec_' + [guid]::NewGuid().ToString('N')
        & $psql @pg -d postgres -c "CREATE DATABASE $recoveryDb OWNER postgres TEMPLATE template0"
        if ($LASTEXITCODE) { throw "No se pudo crear una base desechable para $version" }
        try {
            $restoreArgs = @('-h','127.0.0.1','-p',"$port",'-U','salepichanga_restore_admin','-w',
                '--exit-on-error','--single-transaction','-d',$recoveryDb,(Join-Path $backupRoot ("salepichanga_" + $version + ".dump")))
            & (Join-Path $DirectorioBin 'pg_restore.exe') @restoreArgs
            if ($LASTEXITCODE) { throw "No se pudo restaurar $version" }
            $hashes = & $psql @pg -d $recoveryDb -At -f (Join-Path $PSScriptRoot 'huella_datos_aislado.sql')
            $expected = if ($RespaldoC010) {$baseline -split '\r?\n'} else {
                @(Get-Content (Join-Path $DirectorioEvidencia 'C004_huella_final.txt'))
            }
            if ($LASTEXITCODE -or $hashes.Count -ne 12 -or @(Compare-Object $hashes $expected -CaseSensitive).Count) {
                throw "No coinciden las huellas del respaldo $version"
            }
            $aclQuery = "SELECT has_function_privilege('comunidad_deportiva_app','public.consultar_cupos_publicados(uuid)','EXECUTE') AND NOT has_any_column_privilege('comunidad_deportiva_app','public.auditoria','SELECT')"
            $aclRestored = & $psql @pg -d $recoveryDb -Atc $aclQuery
            if ($LASTEXITCODE -or $aclRestored -ne 't') { throw 'Los permisos de la copia restaurada difieren' }
            Write-Output "RESPALDO|$version|APROBADA"
            if ($RespaldoC010) {
                $fkEvidence = Join-Path $RespaldoC010 'indices_fk.csv'
                & $psql @pg -d $recoveryDb --csv -f (Join-Path $PSScriptRoot 'rendimiento_indices.sql') -o $fkEvidence
                if ($LASTEXITCODE) { throw 'No se pudo verificar cobertura de índices de FK' }
                Import-Csv -LiteralPath $fkEvidence | Where-Object prefijo_btree_no_parcial -eq f |
                    ForEach-Object { "INDICE-FK|$($_.tabla)|$($_.clave_foranea)|SIN-PREFIJO" }
            }
        } finally {
            & $psql @pg -d postgres -c "DROP DATABASE $recoveryDb"
            if ($LASTEXITCODE) { throw 'No se pudo retirar la base desechable de recuperación' }
        }
        if ($RespaldoC010) {
            & (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port -SoloOrden
        }
        return
    }

    if ($ValidarC010) {
        $phase = 'auditoría C010'
        $appSecret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
        try {
            "SET log_statement = 'none'; ALTER ROLE comunidad_deportiva_app PASSWORD '$appSecret';" | & $psql @pg 2>$null
            if ($LASTEXITCODE) { throw 'No se pudo habilitar el login aislado de prueba' }
            foreach ($step in 'aplicacion','reversion','reaplicacion') {
                Write-Output "C010|FASE|$step"
                if ($step -eq 'reversion') {
                    Invoke-SqlFile 'rollback/C010_auditoria_tecnica.sql'
                    if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella tras revertir C010' }
                    continue
                }
                Invoke-SqlFile 'migrations/C010_auditoria_tecnica.sql'
                Invoke-SqlFile 'tests/contexto_tecnico_c010.sql'
                Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
                Invoke-SqlFile 'tests/consulta_c009.sql'
                $pw = $env:PGPASSWORD
                try {
                    $env:PGPASSWORD = $appSecret
                    $commands = @{
                        'AUDITORIA-INSERT' = "INSERT INTO public.auditoria(entidad,entidad_id,accion) SELECT 'prueba',gen_random_uuid(),'INSERT' WHERE false"
                        'AUDITORIA-UPDATE' = 'UPDATE public.auditoria SET accion=accion WHERE false'
                        'AUDITORIA-DELETE' = 'DELETE FROM public.auditoria WHERE false'
                        'ESCRITURA-NEGOCIO' = 'SELECT public.confirmar_inscripcion(gen_random_uuid(),gen_random_uuid())'
                    }
                    foreach ($name in ($commands.Keys | Sort-Object)) {
                        $failureText = (& $psql @pg -U comunidad_deportiva_app -v VERBOSITY=verbose -c $commands[$name] 2>&1 | Out-String)
                        if ($LASTEXITCODE -eq 0 -or $failureText -notmatch '42501:') { throw "Rechazo no comprobado: $name" }
                        Write-Output "C010|$name|42501|APROBADA"
                    }
                } finally {
                    $env:PGPASSWORD = $pw
                }
            }
            $history = & $psql @pg -Atc 'SELECT count(*), count(usuario_id), count(rol_conexion), count(rol_ejecucion) FROM public.auditoria'
            if ($LASTEXITCODE -or $history -ne '20|0|0|0') { throw 'Cambió la atribución histórica' }
            $normal = & $psql @pg -Atc "SELECT 'auditoria', count(*), md5(coalesce(string_agg(j::text, chr(10) ORDER BY j::text COLLATE ""C""), '')) FROM (SELECT to_jsonb(a)-ARRAY['rol_conexion','rol_ejecucion'] AS j FROM public.auditoria a) s"
            $after = Get-DataFingerprint
            $restored = ($after -split '\r?\n' | ForEach-Object { if ($_ -match '^auditoria\|') {$normal} else {$_} }) -join [Environment]::NewLine
            if ($restored -cne $baseline) { throw 'Cambió el contenido histórico de las tablas' }
            Write-Output 'C010|HISTORIA|APROBADA'
        } finally {
            Remove-Variable appSecret -ErrorAction SilentlyContinue
            & $psql @pg -c 'ALTER ROLE comunidad_deportiva_app PASSWORD NULL;' | Out-Null
        }
        return
    }

    if ($RespaldoC007) {
        $phase = 'paquete C008-C009 y recuperación C007'
        $assembly = Join-Path $DirectorioEvidencia ('ensamble_C009_' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $assembly
        $null = & (Join-Path $databaseDir 'deploy/preparar_paquete_de.ps1') -DirectorioSalida $assembly -EnsayoAislado -Continuacion
        $installed = & $psql @pg -Atc "SELECT to_regprocedure('public.consultar_cupos_publicados(uuid)') IS NOT NULL"
        if ($LASTEXITCODE) { throw 'No se pudo comprobar el estado inicial del paquete' }
        if ($installed -eq 'f') {
            & $psql @pg -f (Join-Path $assembly 'salepichanga_aplicar_C008_C009.sql')
            if ($LASTEXITCODE) { throw 'Falló la aplicación inicial consolidada C008-C009' }
            Write-Output 'C008-C009|APLICACIÓN-CONSOLIDADA|APROBADA'
        }
        & $psql @pg -f (Join-Path $assembly 'salepichanga_revertir_C008_C009.sql')
        if ($LASTEXITCODE -or (Get-DataFingerprint) -cne $baseline) { throw 'Falló la reversión consolidada C008-C009' }
        Write-Output 'C008-C009|REVERSIÓN-CONSOLIDADA|APROBADA'
        & $psql @pg -f (Join-Path $assembly 'salepichanga_aplicar_C008_C009.sql')
        if ($LASTEXITCODE -or (Get-DataFingerprint) -cne $baseline) { throw 'Falló la reaplicación consolidada C008-C009' }
        Write-Output 'C008-C009|REAPLICACIÓN-CONSOLIDADA|APROBADA'
        Invoke-SqlFile 'tests/consulta_c009.sql'

        $backupFiles = @(Import-Csv (Join-Path $RespaldoC007 'sha256.csv'))
        if ($backupFiles.Count -ne 2 -or @($backupFiles | Where-Object {
                (Get-FileHash -LiteralPath $_.Path).Hash -cne $_.Hash
            }).Count) { throw 'Cambió el respaldo de C007' }
        $disposable = 'c007_rec_' + [guid]::NewGuid().ToString('N')
        & $psql @pg -d postgres -c "CREATE DATABASE $disposable OWNER postgres TEMPLATE template0"
        if ($LASTEXITCODE) { throw 'No se pudo crear la base de recuperación desechable' }
        try {
            $path = Join-Path $RespaldoC007 'salepichanga_C007.dump'
            $restore = @('-h','127.0.0.1','-p',"$port",'-U','salepichanga_restore_admin','-w',
                         '--exit-on-error','--single-transaction','-d',$disposable,$path)
            & (Join-Path $DirectorioBin 'pg_restore.exe') @restore
            if ($LASTEXITCODE) { throw 'Falló la restauración de C007' }
            $hashes = & $psql @pg -d $disposable -At -f (Join-Path $PSScriptRoot 'huella_datos_aislado.sql')
            if ($LASTEXITCODE -or ($hashes -join [Environment]::NewLine) -cne $baseline) { throw 'Las huellas recuperadas difieren' }
            $owners = & $psql @pg -d $disposable -Atc "SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f' AND proowner='salepichanga_owner'::regrole"
            if ($LASTEXITCODE -or $owners -ne '19') { throw 'Propietario recuperado inesperado' }
            Write-Output 'C007|RECUPERACIÓN|APROBADA'
        } finally {
            & $psql @pg -d postgres -c "DROP DATABASE $disposable"
            if ($LASTEXITCODE) { throw 'No pudo retirarse la base desechable' }
        }
        return
    }

    if ($ValidarC009) {
        $phase = 'consulta C009'
        $secretApp = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
        try {
            "SET log_statement = 'none'; ALTER ROLE comunidad_deportiva_app PASSWORD '$secretApp';" | & $psql @pg 2>$null
            if ($LASTEXITCODE) { throw 'No se pudo preparar la conexión aislada de la app' }
            foreach ($state in 'aplicacion','reversion','reaplicacion') {
                if ($state -eq 'reversion') {
                    Invoke-SqlFile 'rollback/C009_consulta_cupos_app.sql'
                    Write-Output 'C009|REVERSIÓN|APROBADA'
                    continue
                }
                Invoke-SqlFile 'migrations/C009_consulta_cupos_app.sql'
                Invoke-SqlFile 'tests/consulta_c009.sql'
                $savedPassword = $env:PGPASSWORD
                try {
                    $env:PGPASSWORD = $secretApp
                    $probe = & $psql @pg -U comunidad_deportiva_app -Atc "SELECT current_user = 'comunidad_deportiva_app' AND public.consultar_cupos_publicados(gen_random_uuid()) IS NULL AND NOT has_any_column_privilege(current_user,'public.usuarios','SELECT') AND NOT has_any_column_privilege(current_user,'public.encuentros','SELECT')"
                    if ($LASTEXITCODE -or $probe -ne 't') { throw 'Falló la comprobación autenticada de mínimo privilegio' }
                    Write-Output "C009|LOGIN-APP-$state|APROBADA"
                } finally {
                    $env:PGPASSWORD = $savedPassword
                }
            }
            if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella durante C009' }
            Write-Output 'C009|HUELLAS|APROBADA'
        } finally {
            Remove-Variable secretApp -ErrorAction SilentlyContinue
            & $psql @pg -c 'ALTER ROLE comunidad_deportiva_app PASSWORD NULL;' | Out-Null
        }
        return
    }

    if ($ValidarC008) {
        $phase = 'integridad C008'
        foreach ($state in 'aplicacion','reversion','reaplicacion') {
            Write-Output "FASE|$state"
            if ($state -eq 'reversion') {
                Invoke-SqlFile 'rollback/C008_integridad_reconfirmacion.sql'
            } else {
                Invoke-SqlFile 'migrations/C008_integridad_reconfirmacion.sql'
            }
            Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
            if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió una huella histórica con C008' }
            Write-Output "HISTORIA|$state|IGUAL"
        }
        return
    }

    if ($ValidarPaqueteDE) {
        $phase = 'paquete D/E'
        Invoke-SqlFile 'tests/etapa_e_referencias.sql'
        $bundleDir = Join-Path $DirectorioEvidencia ('ensamble_DE_' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $bundleDir
        $null = & (Join-Path $databaseDir 'deploy/preparar_paquete_de.ps1') -DirectorioSalida $bundleDir -EnsayoAislado
        & $psql @pg -f (Join-Path $bundleDir 'salepichanga_revertir_C006_C007.sql')
        if ($LASTEXITCODE -or (Get-DataFingerprint) -cne $baseline) { throw 'Falló la reversión consolidada D/E' }
        Write-Output 'DE|REVERSION-CONSOLIDADA|APROBADA'
        & $psql @pg -f (Join-Path $bundleDir 'salepichanga_aplicar_C006_C007.sql')
        if ($LASTEXITCODE -or (Get-DataFingerprint) -cne $baseline) { throw 'Falló la aplicación consolidada D/E' }
        Write-Output 'DE|REAPLICACION-CONSOLIDADA|APROBADA'
        Invoke-SqlFile 'tests/propietario_c007.sql'
        if ($RespaldoC005) {
            $phase = 'recuperación C005'
            $archives = @(Import-Csv (Join-Path $RespaldoC005 'sha256.csv'))
            if ($archives.Count -ne 2 -or @($archives | Where-Object {
                    (Get-FileHash -LiteralPath $_.Path).Hash -cne $_.Hash
                }).Count) { throw 'El respaldo no coincide con las sumas registradas' }
            $restoreDb = 'c005_recuperacion_' + [guid]::NewGuid().ToString('N')
            & $psql @pg -d postgres -c "CREATE DATABASE $restoreDb OWNER postgres TEMPLATE template0"
            if ($LASTEXITCODE) { throw 'No se pudo crear una base desechable de recuperación' }
            try {
                $archive = Join-Path $RespaldoC005 'salepichanga_C005.dump'
                $restoreArgs = @('-h','127.0.0.1','-p',"$port",'-U','salepichanga_restore_admin','-w',
                                 '--exit-on-error','--single-transaction','-d',$restoreDb,$archive)
                & (Join-Path $DirectorioBin 'pg_restore.exe') @restoreArgs
                if ($LASTEXITCODE) { throw 'No se pudo restaurar C005' }
                $recovered = & $psql @pg -d $restoreDb -At -f (Join-Path $PSScriptRoot 'huella_datos_aislado.sql')
                if ($LASTEXITCODE -or ($recovered -join [Environment]::NewLine) -cne $baseline) {
                    throw 'Diferencias en los datos restaurados'
                }
                $restored = & $psql @pg -d $restoreDb -Atc "SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace AND prokind='f' AND proowner='postgres'::regrole;"
                if ($LASTEXITCODE -or $restored -ne '19') { throw 'Propiedad de funciones restauradas inesperada' }
                Write-Output 'DE|RECUPERACION-C005|APROBADA'
            } finally {
                & $psql @pg -d postgres -c "DROP DATABASE $restoreDb"
                if ($LASTEXITCODE) { throw 'No se pudo retirar la base desechable' }
            }
        }
        return
    }

    if ($ValidarIntegridadDE) {
        $phase = 'integridad D/E'
        Invoke-SqlFile 'tests/etapa_e_referencias.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella durante las pruebas referenciales' }
        Write-Output 'HISTORIA|E-REFERENCIAS|IGUAL'
        return
    }

    if ($ValidarC007) {
        $phase = 'propiedad C007'
        Invoke-SqlFile 'migrations/C007_propietario_aplicativo.sql'
        Invoke-SqlFile 'tests/propietario_c007.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
        Invoke-SqlFile 'rollback/C007_propietario_aplicativo.sql'
        Write-Output 'C007|REVERSION|APROBADA'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella al revertir C007' }
        Invoke-SqlFile 'migrations/C007_propietario_aplicativo.sql'
        Invoke-SqlFile 'tests/propietario_c007.sql'
        Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella al reaplicar C007' }
        Write-Output 'C007|HISTORIA|IGUAL'
        return
    }

    if ($ValidarC006) {
        $phase = 'seguridad C006'
        $currentInventory = Join-Path $DirectorioEvidencia ('C006_pre_' + [guid]::NewGuid().ToString('N') + '.csv')
        & $psql @pg --csv -f (Join-Path $PSScriptRoot 'etapa_a_diagnostico.sql') -o $currentInventory
        if ($LASTEXITCODE) { throw 'No se pudo leer el catálogo aislado' }
        $reference = Join-Path $DirectorioEvidencia 'deploy_post_d058f9f9e7eb4dcd9d058214365fc5b1.csv'
        $original = @{}; $isolated = @{}
        Import-Csv -LiteralPath $reference | ForEach-Object {$original[$_.seccion]=$_.resultado}
        Import-Csv -LiteralPath $currentInventory | ForEach-Object {$isolated[$_.seccion]=$_.resultado}
        foreach ($key in '02_conteos','05_columnas','07_indices','09_triggers','14_acceso_efectivo_app') {
            if ($original[$key] -cne $isolated[$key]) { throw "Catálogo aislado distinto en $key" }
        }
        $functionProps = 'firma','search_path_explicito','security_definer','definicion','app_execute'
        $originFunctions = $original['08_funciones'] | ConvertFrom-Json | Sort-Object firma | Select-Object $functionProps | ConvertTo-Json -Compress -Depth 5
        $isolatedFunctions = $isolated['08_funciones'] | ConvertFrom-Json | Sort-Object firma | Select-Object $functionProps | ConvertTo-Json -Compress -Depth 5
        if ($originFunctions -cne $isolatedFunctions -or
            $baseline -cne ((Get-Content (Join-Path $DirectorioEvidencia 'C004_huella_final.txt')) -join [Environment]::NewLine)) {
            throw 'Las funciones o los datos difieren de la línea base posterior a C005'
        }
        Write-Output 'BASELINE|C005|FUNCIONES-CATALOGO-HUELLA|APROBADA'
        $appSecret = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
        $appCredential = ConvertTo-SecureString $appSecret -AsPlainText -Force
        try {
            "SET log_statement = 'none'; ALTER ROLE comunidad_deportiva_app PASSWORD '$appSecret';" |
                & $psql @pg 2>$null
            if ($LASTEXITCODE) { throw 'No se pudo preparar el LOGIN aislado' }
            foreach ($testPhase in 'previa','posterior','reversion','reaplicacion') {
                switch ($testPhase) {
                    'posterior' { Invoke-SqlFile 'migrations/C006_funciones_minimo_privilegio.sql' }
                    'reversion' { Invoke-SqlFile 'rollback/C006_funciones_minimo_privilegio.sql' }
                    'reaplicacion' { Invoke-SqlFile 'migrations/C006_funciones_minimo_privilegio.sql' }
                }
                & (Join-Path $PSScriptRoot 'permisos_c006.ps1') -Psql $psql -Puerto $port -Fase $testPhase -Credencial $appCredential
                if ($testPhase -in 'posterior','reversion','reaplicacion') {
                    Write-Output "REGRESION|$testPhase"
                    Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
                }
            }
            if ((Get-DataFingerprint) -cne $baseline) { throw 'Los datos cambiaron durante el ensayo C006' }
            Write-Output 'HISTORIA|C006|IGUAL'
        } finally {
            $appCredential.Dispose()
            Remove-Variable appSecret -ErrorAction SilentlyContinue
            & $psql @pg -c 'ALTER ROLE comunidad_deportiva_app PASSWORD NULL;' | Out-Null
        }
        return
    }

    if ($ValidarEnsamblado) {
        $phase = 'paquete transaccional'
        $packageDir = Join-Path $DirectorioEvidencia ('ensamble_' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $packageDir
        $null = & (Join-Path $databaseDir 'deploy/preparar_paquete_origen.ps1') -DirectorioSalida $packageDir -EnsayoAislado
        & $psql @pg -f (Join-Path $packageDir 'salepichanga_revertir_C002_C005.sql')
        if ($LASTEXITCODE) { throw 'Falló la reversión en una única transacción' }
        $historical = ($baseline -split '\r?\n' |
            Where-Object { $_ -notmatch '^(reconfirmaciones|reprogramaciones)\|' }) -join [Environment]::NewLine
        if ((Get-DataFingerprint) -cne $historical) { throw 'Alteración de datos al revertir el ensamble' }
        Write-Output 'ENSAMBLADO|reversion|APROBADA'
        & $psql @pg -f (Join-Path $packageDir 'salepichanga_aplicar_C002_C005.sql')
        if ($LASTEXITCODE) { throw 'Falló la aplicación en una única transacción' }
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Alteración de datos al aplicar el ensamble' }
        Write-Output 'ENSAMBLADO|reaplicacion|APROBADA'
        Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
        return
    }

    if ($ValidarMatriz) {
        $phase = 'matriz y bordes'
        Invoke-SqlFile 'tests/etapa_b_matriz_cierre.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Cambió la huella tras validar la matriz' }
        Write-Output 'HISTORIA|matriz|IGUAL'
        return
    }

    if ($CerrarAcl) {
        $phase = 'ACL nuevas'
        Invoke-SqlFile 'migrations/C005_acl_funciones_nuevas.sql'
        Invoke-SqlFile 'rollback/C005_acl_funciones_nuevas.sql'
        Invoke-SqlFile 'migrations/C005_acl_funciones_nuevas.sql'
        Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'Los datos cambiaron al ajustar ACL' }
        Write-Output 'ACL|C005|APLICADA-REVERTIDA-REAPLICADA'
        $baseline | Set-Content -LiteralPath (Join-Path $DirectorioEvidencia 'C004_huella_final.txt') -Encoding utf8
        $consumerQuery = @'
WITH candidates AS (
    SELECT p.oid::regprocedure::text AS objeto, pg_get_functiondef(p.oid) AS codigo
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prokind IN ('f','p')
    UNION ALL
    SELECT schemaname || '.' || viewname, definition FROM pg_views WHERE schemaname = 'public'
    UNION ALL
    SELECT schemaname || '.' || matviewname, definition FROM pg_matviews WHERE schemaname = 'public'
    UNION ALL
    SELECT i.indexrelid::regclass::text, pg_get_indexdef(i.indexrelid)
    FROM pg_index i JOIN pg_class c ON c.oid = i.indrelid
    JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public'
    UNION ALL
    SELECT c.conname, pg_get_constraintdef(c.oid)
    FROM pg_constraint c JOIN pg_namespace n ON n.oid = c.connamespace WHERE n.nspname = 'public'
)
SELECT 'CONSUMIDOR|' || objeto FROM candidates
WHERE regexp_replace(codigo, '^CREATE (OR REPLACE )?FUNCTION [^\n]+', '')
      ~ 'obtener_cupos_(disponibles|efectivos)\s*\('
ORDER BY objeto;
'@
        & $psql @pg -Atc $consumerQuery
        if ($LASTEXITCODE) { throw 'Falló la verificación de consumidores de cupos' }
        return
    }

    if ($ValidarConcurrencia) {
        $phase = 'concurrencia C004'
        & (Join-Path $PSScriptRoot 'concurrencia_c004.ps1') -Psql $psql -Puerto $port
        if ((Get-DataFingerprint) -cne $baseline) { throw 'La huella cambió durante concurrencia' }
        Write-Output 'HISTORIA|concurrencia|IGUAL'
        return
    }

    if ($CerrarReprogramacion) {
        $phase = 'C004 previa'
        Write-Output "FASE|$phase"
        Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
        Invoke-SqlFile 'migrations/C004_reprogramacion.sql'

        $phase = 'C004 posterior'
        Write-Output "FASE|$phase"
        Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_reglas.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_adicional.sql'
        $historical = (Get-DataFingerprint) -split '\r?\n' |
            Where-Object { $_ -notmatch '^(reconfirmaciones|reprogramaciones)\|' }
        if (($historical -join [Environment]::NewLine) -cne $baseline) { throw 'La huella histórica cambió' }
        Write-Output 'HISTORIA|C004 posterior|IGUAL'

        $phase = 'reversion completa'
        Write-Output "FASE|$phase"
        Invoke-SqlFile 'rollback/C004_reprogramacion.sql'
        Invoke-SqlFile 'rollback/C003_grupo_2.sql'
        Invoke-SqlFile 'rollback/C002_grupo_1.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'La huella histórica cambió al revertir' }
        Write-Output 'HISTORIA|reversion completa|IGUAL'

        $phase = 'reaplicacion completa'
        Write-Output "FASE|$phase"
        Invoke-SqlFile 'migrations/C002_grupo_1.sql'
        Invoke-SqlFile 'migrations/C003_grupo_2.sql'
        Invoke-SqlFile 'migrations/C004_reprogramacion.sql'
        Invoke-SqlFile 'tests/etapa_b_reprogramacion.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_reglas.sql'
        Invoke-SqlFile 'tests/etapa_b_regresion_adicional.sql'
        $final = Get-DataFingerprint
        $historicFinal = ($final -split '\r?\n' | Where-Object { $_ -notmatch '^(reconfirmaciones|reprogramaciones)\|' }) -join [Environment]::NewLine
        if ($historicFinal -cne $baseline -or
            @($final -split '\r?\n' | Where-Object { $_ -match '^(reconfirmaciones|reprogramaciones)\|0\|' }).Count -ne 2) {
            throw 'Cambios de datos inesperados al reaplicar'
        }
        Write-Output 'HISTORIA|reaplicacion completa|IGUAL'
        $inventory = Join-Path $DirectorioEvidencia ('C004_inventario_' + [guid]::NewGuid().ToString('N') + '.csv')
        & $psql @pg --csv -f (Join-Path $PSScriptRoot 'etapa_a_diagnostico.sql') -o $inventory
        if ($LASTEXITCODE) { throw 'Falló el inventario C004' }
        (Import-Csv -LiteralPath $inventory | Where-Object seccion -eq '02_conteos').resultado
        return
    }

    if ($ValidarPaqueteAplicado) {
        $phase = 'adicional'
        Write-Output "FASE|$phase"
        Invoke-SqlFile 'tests/etapa_b_regresion_adicional.sql'
        if ((Get-DataFingerprint) -cne $baseline) { throw 'La huella histórica cambió en la prueba adicional' }
        Write-Output 'HISTORIA|adicional|IGUAL'
        return
    }

    $phase = 'previa'
    Write-Output "FASE|$phase"
    Invoke-SqlFile 'tests/etapa_b_regresion_c001.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'

    $phase = 'aplicacion'
    Write-Output "FASE|$phase"
    Invoke-SqlFile 'migrations/C002_grupo_1.sql'
    Invoke-SqlFile 'migrations/C003_grupo_2.sql'

    $phase = 'posterior'
    Write-Output "FASE|$phase"
    Invoke-SqlFile 'tests/etapa_b_regresion_c001.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_reglas.sql'
    if ((Get-DataFingerprint) -cne $baseline) { throw 'La huella histórica cambió' }
    Write-Output 'HISTORIA|posterior|IGUAL'

    $phase = 'reversion'
    Write-Output "FASE|$phase"
    Invoke-SqlFile 'rollback/C003_grupo_2.sql'
    Invoke-SqlFile 'rollback/C002_grupo_1.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_c001.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
    if ((Get-DataFingerprint) -cne $baseline) { throw 'La huella histórica cambió al revertir' }
    Write-Output 'HISTORIA|reversion|IGUAL'

    $phase = 'reaplicacion'
    Write-Output "FASE|$phase"
    Invoke-SqlFile 'migrations/C002_grupo_1.sql'
    Invoke-SqlFile 'migrations/C003_grupo_2.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_c001.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_operaciones.sql'
    Invoke-SqlFile 'tests/etapa_b_regresion_reglas.sql'
    if ((Get-DataFingerprint) -cne $baseline) { throw 'La huella histórica cambió al reaplicar' }
    Write-Output 'HISTORIA|reaplicacion|IGUAL'

    $inventory = Join-Path $DirectorioEvidencia ('paquete_inventario_' + [guid]::NewGuid().ToString('N') + '.csv')
    & $psql @pg --csv -f (Join-Path $PSScriptRoot 'etapa_a_diagnostico.sql') -o $inventory
    if ($LASTEXITCODE) { throw 'Falló el inventario final' }
    (Import-Csv -LiteralPath $inventory | Where-Object seccion -eq '02_conteos').resultado
} catch {
    throw "Fase $phase. $($_.Exception.Message)"
} finally {
    Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
    & $pgCtl -D $data -m fast -w stop
}
