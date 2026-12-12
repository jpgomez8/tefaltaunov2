param(
    [Parameter(Mandatory)][string]$Psql,
    [Parameter(Mandatory)][int]$Puerto,
    [switch]$Aislamientos,
    [switch]$VerificarC011,
    [switch]$SoloOrden,
    [switch]$VerificarC012,
    [switch]$SoloAsistencias,
    [switch]$SoloCierreG
)

$ErrorActionPreference = 'Stop'
$admin = @('-X', '-w', '-qAt', '-v', 'ON_ERROR_STOP=1', '-h', '127.0.0.1', '-p', "$Puerto",
           '-U', 'salepichanga_restore_admin')
$identity = & $Psql @admin -d salepichanga_db -c 'SELECT system_identifier FROM pg_control_system()'
if ($LASTEXITCODE -or $identity -ne '7715991822231725152') { throw 'Identidad de concurrencia incorrecta' }
$clone = 'c004_concurrencia_' + [guid]::NewGuid().ToString('N')

function Invoke-Clone([string]$sql) {
    $result = & $Psql @admin -d $clone -c $sql
    if ($LASTEXITCODE) { throw 'Falló comprobación en la copia de concurrencia' }
    $result
}

function Start-Connection([string]$application, [string]$sql) {
    $info = [Diagnostics.ProcessStartInfo]::new($Psql)
    $info.UseShellExecute = $false
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.CreateNoWindow = $true
    $info.Environment['PGAPPNAME'] = $application
    foreach ($arg in ($admin + @('-v','VERBOSITY=verbose','-d',$clone,'-c',$sql))) {
        $info.ArgumentList.Add($arg)
    }
    $process = [Diagnostics.Process]::Start($info)
    @{
        Process = $process
        Output = $process.StandardOutput.ReadToEndAsync()
        Errors = $process.StandardError.ReadToEndAsync()
    }
}

function Wait-Event([string]$application, [string]$eventType, [string]$event = '') {
    for ($probe = 0; $probe -lt 12; $probe++) {
        $value = Invoke-Clone "SELECT coalesce((SELECT wait_event || ':' || pid || ':' || array_to_string(pg_blocking_pids(pid), ',') FROM pg_stat_activity WHERE datname = current_database() AND application_name = '$application' AND wait_event_type = '$eventType'), '');"
        if ($value -and ($event -eq '' -or $value.Split(':')[0] -eq $event)) { return $value }
        Start-Sleep -Milliseconds 40
    }
    return ''
}

$cases = @(
    @('ultima_vacante',
      'SELECT (public.confirmar_inscripcion(inscripcion_a, organizador)).estado',
      'SELECT (public.confirmar_inscripcion(inscripcion_b, organizador)).estado',
      'P0001','',
      'SELECT public.obtener_cupos_disponibles(encuentro) = 0 AND (SELECT count(*) FROM public.inscripciones WHERE encuentro_id = encuentro AND estado = ''CONFIRMADA'') = 1'),
    @('reprogramar',
      'SELECT public.reprogramar_encuentro(solicitud, encuentro, organizador, ''Concurrente'', now()+interval ''4 days'', now()+interval ''5 days'', now()+interval ''3 days'')',
      'SELECT (public.confirmar_inscripcion(inscripcion_b, organizador)).estado',
      'P0001','',
      'SELECT public.obtener_cupos_disponibles(encuentro) = 1 AND public.obtener_cupos_efectivos(encuentro) = 0'),
    @('reconfirmar',
      'SELECT public.responder_reconfirmacion(solicitud, inscripcion_a, jugador_a, true)',
      'SELECT public.responder_reconfirmacion(solicitud, inscripcion_a, jugador_a, true)',
      '00000','ACEPTADA',
      'SELECT public.obtener_cupos_disponibles(encuentro) = 1 AND public.obtener_cupos_efectivos(encuentro) = 1'),
    @('cancelar',
      'SELECT (public.cancelar_encuentro(encuentro, organizador, ''Concurrente'')).estado',
      'SELECT public.responder_reconfirmacion(solicitud, inscripcion_a, jugador_a, true)',
      'P0001','',
      'SELECT public.obtener_cupos_efectivos(encuentro) = 0 AND EXISTS (SELECT FROM public.reconfirmaciones WHERE reprogramacion_id = solicitud AND respuesta = ''CANCELADA'')'),
    @('asistencia',
      'INSERT INTO public.asistencias (inscripcion_id) SELECT inscripcion_a',
      'INSERT INTO public.asistencias (inscripcion_id) SELECT inscripcion_a',
      '23505','',
      'SELECT (SELECT count(*) FROM public.asistencias WHERE inscripcion_id = inscripcion_a) = 1'),
    @('vencimiento',
      '',
      'SELECT public.responder_reconfirmacion(solicitud, inscripcion_a, jugador_a, true)',
      '00000','VENCIDA',
      'SELECT public.obtener_cupos_disponibles(encuentro) = 2 AND public.obtener_cupos_efectivos(encuentro) = 2')
)
if ($Aislamientos) {
    foreach ($suffix in 'rr','ser') {
        $entry = @($cases[0].Clone())
        $entry[0] = 'ultima_' + $suffix
        $entry[3] = if ($suffix -eq 'rr' -and $VerificarC011) { '0A000' } else { '40001' }
        $cases += ,$entry
    }
    $cases += ,@('capacidad',
        'UPDATE public.encuentros e SET vacantes_ofertadas=1 FROM (SELECT encuentro',
        'SELECT (public.confirmar_inscripcion(inscripcion_b, organizador)).estado',
        'P0001','',
        'SELECT public.obtener_cupos_disponibles(encuentro)=0 AND (SELECT vacantes_ofertadas FROM public.encuentros WHERE id=encuentro)=1')
    $cases += ,@('cierre',
        'SELECT (public.cerrar_convocatoria(encuentro, organizador)).estado',
        'SELECT (public.confirmar_inscripcion(inscripcion_b, organizador)).estado',
        'P0001','',
        'SELECT public.obtener_cupos_efectivos(encuentro)=0 AND (SELECT estado FROM public.inscripciones WHERE id=inscripcion_b)=''VENCIDA''')
}
if ($VerificarC011) {
    $cases = @($cases | Where-Object { $_[0] -in 'ultima_vacante','ultima_rr','ultima_ser' })
}
if ($SoloOrden) { $cases = @() }
if ($SoloAsistencias) {
    $cases = @(
        ($cases | Where-Object { $_[0] -eq 'asistencia' }),
        @('asis_finalizar',
          'SELECT (public.finalizar_encuentro(encuentro, organizador)).estado',
          'INSERT INTO public.asistencias(inscripcion_id) SELECT inscripcion_a',
          '00000','',
          'SELECT EXISTS (SELECT FROM public.encuentros WHERE id=encuentro AND estado = ''FINALIZADO'') AND (SELECT count(*) FROM public.asistencias WHERE inscripcion_id=inscripcion_a)=1'),
        @('asis_baja',
          'INSERT INTO public.asistencias(inscripcion_id) SELECT inscripcion_a',
          'SELECT (public.dar_baja_inscripcion(inscripcion_a,jugador_a)).estado',
          'P0001','',
          'SELECT EXISTS (SELECT FROM public.inscripciones WHERE id=inscripcion_a AND estado = ''CONFIRMADA'') AND (SELECT count(*) FROM public.asistencias WHERE inscripcion_id=inscripcion_a)=1'),
        @('asis_edicion','','','00000','',
          'SELECT EXISTS (SELECT FROM public.asistencias WHERE inscripcion_id=inscripcion_a AND observaciones = ''segunda'') AND (SELECT count(*) FROM public.auditoria d JOIN public.asistencias a ON d.entidad_id=a.id WHERE a.inscripcion_id=inscripcion_a AND d.entidad=''asistencias'' AND d.accion=''UPDATE'' AND d.rol_conexion IS NOT NULL)=2'),
        @('asis_admin','','',
          '00000','',
          'SELECT EXISTS (SELECT FROM public.inscripciones WHERE id=inscripcion_a AND estado=''CONFIRMADA'' AND confirmada_en IS NOT NULL) AND (SELECT count(*) FROM public.asistencias WHERE inscripcion_id=inscripcion_a)=1')
    )
}
if ($SoloCierreG) {
    $cancel = 'SELECT (public.cancelar_encuentro(encuentro,organizador,''Ensayo G'')).estado'
    $close = 'SELECT (public.cerrar_convocatoria(encuentro,organizador)).estado'
    $confirm = 'SELECT (public.confirmar_inscripcion(inscripcion_b,organizador)).estado'
    $canceled = 'SELECT EXISTS(SELECT FROM public.encuentros WHERE id=encuentro AND estado=''CANCELADO'') AND (SELECT count(*) FROM public.inscripciones WHERE encuentro_id=encuentro AND estado=''CANCELADA_PARTIDO'')=2'
    $closed = 'SELECT EXISTS(SELECT FROM public.encuentros WHERE id=encuentro AND cierre_manual_en IS NOT NULL) AND public.obtener_cupos_efectivos(encuentro)=0'
    $reschedule = 'SELECT public.reprogramar_encuentro(solicitud,encuentro,organizador,''Revision G'',now()+interval ''4 days'',now()+interval ''5 days'',now()+interval ''3 days'')'
    $rescheduleNew = 'SELECT public.reprogramar_encuentro(gen_random_uuid(),encuentro,organizador,''Revision posterior'',now()+interval ''5 days'',now()+interval ''6 days'',now()+interval ''4 days'')'
    $cases = @(
        @('cancelar_confirmar',$cancel,$confirm,'P0001','',$canceled),
        @('cancelar_baja',$cancel,'SELECT (public.dar_baja_inscripcion(inscripcion_a,jugador_a)).estado','P0001','',$canceled),
        @('cancelar_cierre',$cancel,$close,'P0001','',$canceled),
        @('cierre_postular',$close,'INSERT INTO public.inscripciones(encuentro_id,usuario_id) SELECT encuentro,jugador_b','P0001','',
          $closed+" AND (SELECT count(*) FROM public.inscripciones WHERE encuentro_id=encuentro)=1"),
        @('doble_cancelar',$cancel,$cancel,'00000','CANCELADO',
          $canceled+" AND (SELECT count(*) FROM public.auditoria WHERE entidad_id=encuentro AND datos_nuevos->>'estado'='CANCELADO')=1"),
        @('doble_cerrar',$close,$close,'00000','PUBLICADO',
          $closed+" AND (SELECT count(*) FROM public.auditoria WHERE entidad_id=encuentro AND datos_nuevos->>'cierre_manual_en' IS NOT NULL)=1"),
        @('doble_reprogramar',$reschedule,$rescheduleNew,'00000','',
          'SELECT (SELECT count(*) FROM public.reprogramaciones WHERE encuentro_id=encuentro)=2 AND (SELECT respuesta FROM public.reconfirmaciones WHERE reprogramacion_id=solicitud AND inscripcion_id=inscripcion_a)=''SUSTITUIDA'' AND public.obtener_cupos_efectivos(encuentro)=0'),
        @('revision_obsoleta',$rescheduleNew,'SELECT public.responder_reconfirmacion(solicitud,inscripcion_a,jugador_a,true)','00000','SUSTITUIDA',
          'SELECT (SELECT respuesta FROM public.reconfirmaciones WHERE reprogramacion_id=solicitud AND inscripcion_id=inscripcion_a)=''SUSTITUIDA'' AND public.obtener_cupos_disponibles(encuentro)=1'),
        @('vencimiento_rechazo','','SELECT public.responder_reconfirmacion(solicitud,inscripcion_a,jugador_a,false)','00000','VENCIDA',
          'SELECT public.obtener_cupos_disponibles(encuentro)=2 AND public.obtener_cupos_efectivos(encuentro)=2'),
        @('capacidad_reserva',$reschedule,'','P0001','',
          'SELECT (SELECT vacantes_ofertadas FROM public.encuentros WHERE id=encuentro)=2 AND public.obtener_cupos_disponibles(encuentro)=0')
    )
}

& $Psql @admin -d postgres -c "CREATE DATABASE $clone TEMPLATE salepichanga_db;"
if ($LASTEXITCODE) { throw 'No se pudo crear la base desechable' }
try {
    & $Psql @admin -d $clone -f (Join-Path $PSScriptRoot 'concurrencia_c004_fixture.sql')
    if ($LASTEXITCODE) { throw 'No se pudieron generar los datos sintéticos de concurrencia' }

    foreach ($case in $cases) {
        $name, $first, $second, $expectedState, $expectedText, $verify = $case
        $fixture = " FROM public.fixture_concurrencia_c004 WHERE caso = '$name';"
        $limits = "SET lock_timeout = '6s'; SET statement_timeout = '10s';"
        if ($name -like 'vencimiento*') {
            $null = Invoke-Clone "SELECT public.reprogramar_encuentro(solicitud, encuentro, organizador, 'Vencimiento concurrente', now()+interval '4 days', now()+interval '5 days', now()+interval '3 days', 3)$fixture"
        }
        $firstSql = if ($name -eq 'asis_edicion') {
            "UPDATE public.asistencias a SET observaciones='primera' FROM public.fixture_concurrencia_c004 f WHERE f.caso='asis_edicion' AND a.inscripcion_id=f.inscripcion_a;"
        } elseif ($name -eq 'asis_admin') {
            @'
SELECT e.id FROM public.encuentros e JOIN public.fixture_concurrencia_c004 f ON e.id=f.encuentro WHERE f.caso='asis_admin' FOR UPDATE OF e;
DO $test$
BEGIN
    BEGIN
        UPDATE public.inscripciones i SET confirmada_en=NULL
        FROM public.fixture_concurrencia_c004 f WHERE f.caso='asis_admin' AND i.id=f.inscripcion_a;
        RAISE EXCEPTION 'Se modifico la confirmacion historica';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
END;
$test$;
'@
        } elseif ($name -eq 'capacidad') {
            "UPDATE public.encuentros e SET vacantes_ofertadas=1 FROM public.fixture_concurrencia_c004 f WHERE f.caso='capacidad' AND e.id=f.encuentro;"
        } elseif ($name -like 'vencimiento*') {
            "SELECT id FROM public.encuentros WHERE id = (SELECT encuentro FROM public.fixture_concurrencia_c004 WHERE caso = '$name') FOR UPDATE;"
        } else { "$first$fixture" }
        $secondSql = if ($name -eq 'asis_edicion') {
            "UPDATE public.asistencias a SET observaciones='segunda' FROM public.fixture_concurrencia_c004 f WHERE f.caso='asis_edicion' AND a.inscripcion_id=f.inscripcion_a;"
        } elseif ($name -eq 'asis_admin') {
            "INSERT INTO public.asistencias(inscripcion_id) SELECT inscripcion_a $fixture"
        } elseif ($name -eq 'capacidad_reserva') {
            "UPDATE public.encuentros e SET vacantes_ofertadas=1 FROM public.fixture_concurrencia_c004 f WHERE f.caso='capacidad_reserva' AND e.id=f.encuentro;"
        } else { "$second$fixture" }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $iso = switch ($name) {
            'ultima_rr' { 'REPEATABLE READ' }
            'ultima_ser' { 'SERIALIZABLE' }
            default { 'READ COMMITTED' }
        }
        $startUtc = [DateTime]::UtcNow.ToString('o')
        $isoA = if ($VerificarC011 -and $name -eq 'ultima_rr') {'READ COMMITTED'} else {$iso}
        $a = Start-Connection "c004_a_$name" "$limits BEGIN ISOLATION LEVEL $isoA; $firstSql SELECT pg_sleep(4); COMMIT;"
        $activeA = Wait-Event "c004_a_$name" 'Timeout' 'PgSleep'
        if (-not $activeA) { throw "La conexión A no adquirió el bloqueo: $name" }
        $b = Start-Connection "c004_b_$name" "$limits BEGIN ISOLATION LEVEL $iso; $secondSql COMMIT;"
        $lock = Wait-Event "c004_b_$name" 'Lock'
        if (-not $a.Process.WaitForExit(10000) -or -not $b.Process.WaitForExit(10000)) {
            throw "Conexiones fuera de plazo: $name"
        }
        $errorText = $b.Errors.GetAwaiter().GetResult()
        $state = if ($b.Process.ExitCode -eq 0) { '00000' } elseif ($errorText -match '(?:ERROR|FATAL):\s+([0-9A-Z]{5}):') { $Matches[1] } else { 'DESCONOCIDO' }
        $actualText = $b.Output.GetAwaiter().GetResult().Trim()
        $integrity = (Invoke-Clone "$verify$fixture") -eq 't'
        $status = if ($a.Process.ExitCode -ne 0 -or -not $lock) {
            'INSTRUMENTAL'
        } elseif (-not $integrity -or $state -ne $expectedState -or
                  ($expectedText -and $actualText -ne $expectedText)) { 'FALLIDA' } else { 'APROBADA' }
        $endUtc = [DateTime]::UtcNow.ToString('o')
        Write-Output "CONCURRENCIA|$name|$state|$lock|$($clock.ElapsedMilliseconds)|$status|$iso|$activeA|$startUtc|$endUtc|$integrity|$($a.Process.ExitCode)"
    }
    if ($Aislamientos) {
        $proof = "SELECT count(*) FROM public.auditoria WHERE entidad_id=(SELECT inscripcion_a FROM public.fixture_concurrencia_c004 WHERE caso='interrupcion')"
        $before = Invoke-Clone $proof
        $interrupted = Start-Connection 'fgh_interrupcion' @'
BEGIN;
SELECT public.confirmar_inscripcion(inscripcion_a, organizador) FROM public.fixture_concurrencia_c004 WHERE caso='interrupcion';
SELECT pg_sleep(3);
'@
        $event = Wait-Event 'fgh_interrupcion' 'Timeout' 'PgSleep'
        if (-not $event) { throw 'No se alcanzó la barrera de desconexión' }
        $pidPostgres = $event.Split(':')[1]
        $terminated = Invoke-Clone "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE pid=$pidPostgres AND datname=current_database() AND application_name='fgh_interrupcion'"
        if ($terminated -ne 't' -or -not $interrupted.Process.WaitForExit(5000)) { throw 'Falló la interrupción controlada' }
        $message = $interrupted.Errors.GetAwaiter().GetResult()
        $preserved = Invoke-Clone "SELECT estado FROM public.inscripciones WHERE id=(SELECT inscripcion_a FROM public.fixture_concurrencia_c004 WHERE caso='interrupcion')"
        if ($message -notmatch '57P01' -or $preserved -ne 'PENDIENTE' -or (Invoke-Clone $proof) -ne $before) {
            throw 'La desconexión no conservó estado y auditoría'
        }
        Write-Output "CONCURRENCIA|interrupcion|57P01|pid:$pidPostgres||APROBADA|READ COMMITTED|||True|"
    }
    if ($Aislamientos -or $SoloOrden) {
        $orderA = Start-Connection 'fgh_orden_a' @'
SET lock_timeout='9s'; SET statement_timeout='15s';
BEGIN;
SELECT e.id FROM public.encuentros e JOIN public.fixture_concurrencia_c004 f ON f.encuentro=e.id WHERE f.caso='orden_dml' FOR UPDATE OF e;
SELECT pg_sleep(5);
SELECT public.cancelar_encuentro(encuentro,organizador,'Prueba de orden administrativo') FROM public.fixture_concurrencia_c004 WHERE caso='orden_dml';
COMMIT;
'@
        $orderAEvent = Wait-Event 'fgh_orden_a' 'Timeout' 'PgSleep'
        if (-not $orderAEvent) { throw 'No se obtuvo la primera barrera de orden de bloqueos' }
        $orderB = Start-Connection 'fgh_orden_b' @'
SET lock_timeout='9s'; SET statement_timeout='15s';
BEGIN;
SELECT pg_backend_pid();
UPDATE public.inscripciones i SET mensaje='Edicion administrativa'
FROM public.fixture_concurrencia_c004 f WHERE f.caso='orden_dml' AND i.id=f.inscripcion_b;
COMMIT;
'@
        $orderBEvent = if ($VerificarC012) { '' } else { Wait-Event 'fgh_orden_b' 'Lock' }
        if (-not $orderA.Process.WaitForExit(16000) -or -not $orderB.Process.WaitForExit(16000)) {
            throw 'Las conexiones de orden no terminaron en el plazo'
        }
        $orderErrorA = $orderA.Errors.GetAwaiter().GetResult()
        $orderErrorB = $orderB.Errors.GetAwaiter().GetResult()
        $deadA = $orderErrorA -match '40P01:'
        $deadB = $orderErrorB -match '40P01:'
        $snapshot = Invoke-Clone "SELECT e.estado, i.estado, coalesce(i.mensaje,'') FROM public.fixture_concurrencia_c004 f JOIN public.encuentros e ON e.id=f.encuentro JOIN public.inscripciones i ON i.id=f.inscripcion_b WHERE f.caso='orden_dml'"
        if ($VerificarC012 -and $orderErrorB -match '55P03:' -and $orderA.Process.ExitCode -eq 0 -and
            $snapshot -eq 'CANCELADO|CANCELADA_PARTIDO|') {
            $participant = $orderB.Output.GetAwaiter().GetResult().Trim()
            Write-Output "CONCURRENCIA|orden_dml|55P03|nowait:$participant||APROBADA|READ COMMITTED|$orderAEvent|||True|0"
        } elseif (($deadA -and $orderB.Process.ExitCode -eq 0 -and $snapshot -eq 'PUBLICADO|PENDIENTE|Edicion administrativa') -or
            ($deadB -and $orderA.Process.ExitCode -eq 0 -and $snapshot -eq 'CANCELADO|CANCELADA_PARTIDO|')) {
            Write-Output "CONCURRENCIA|orden_dml|40P01|$orderBEvent||RIESGO_CONFIRMADO|READ COMMITTED|$orderAEvent|||True|$($orderA.Process.ExitCode)"
        } else {
            $codeA = [regex]::Match($orderErrorA,'(?:ERROR|FATAL):\s+([0-9A-Z]{5}):').Groups[1].Value
            $codeB = [regex]::Match($orderErrorB,'(?:ERROR|FATAL):\s+([0-9A-Z]{5}):').Groups[1].Value
            Write-Output "ORDEN|NO-CONCLUYENTE|$codeA|$codeB|$orderBEvent"
        }
    }
} finally {
    & $Psql @admin -d postgres -c "DROP DATABASE $clone;"
    if ($LASTEXITCODE) { throw 'No se pudo retirar la base desechable' }
}
