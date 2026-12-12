param(
    [Parameter(Mandatory)][string]$Psql,
    [Parameter(Mandatory)][int]$Puerto,
    [Parameter(Mandatory)][string]$Fase,
    [Parameter(Mandatory)][securestring]$Credencial
)

$ErrorActionPreference = 'Stop'
$adminPassword = $env:PGPASSWORD
$app = @('-X','-w','-qAt','-v','ON_ERROR_STOP=1','-v','VERBOSITY=verbose',
         '-h','127.0.0.1','-p',"$Puerto",'-U','comunidad_deportiva_app','-d','salepichanga_db')
$checks = @(
    @('APP-CONEXION', "SELECT session_user = 'comunidad_deportiva_app' AND current_user = session_user", '00000','t'),
    @('APP-MEMBRESIA', "SELECT NOT pg_has_role(session_user, 'postgres', 'SET')", '00000','t'),
    @('APP-USUARIOS', 'SELECT 1 FROM public.usuarios LIMIT 0', '42501',''),
    @('APP-SESIONES', 'SELECT 1 FROM public.sesiones LIMIT 0', '42501',''),
    @('APP-AUDITORIA', 'SELECT 1 FROM public.auditoria LIMIT 0', '42501',''),
    @('APP-REPROGRAMACIONES', 'SELECT 1 FROM public.reprogramaciones LIMIT 0', '42501',''),
    @('APP-CUPO-FISICO', 'SELECT public.obtener_cupos_disponibles(gen_random_uuid())', '42501',''),
    @('APP-CUPO-EFECTIVO', 'SELECT public.obtener_cupos_efectivos(gen_random_uuid())', '42501',''),
    @('APP-TEMP', 'BEGIN; CREATE TEMP TABLE verificacion_temp_c006 (id integer); ROLLBACK;', '00000',''),
    @('APP-EXECUTE-EFECTIVO', "SELECT has_function_privilege(session_user, 'public.obtener_cupos_disponibles(uuid)', 'EXECUTE')", '00000', $(if($Fase -in 'previa','reversion'){'t'}else{'f'}))
)
try {
    $env:PGPASSWORD = [Net.NetworkCredential]::new('', $Credencial).Password
    foreach ($check in $checks) {
        $id,$sql,$expected,$value = $check
        $raw = (& $Psql @app -c $sql 2>&1 | Out-String).Trim()
        $state = if ($LASTEXITCODE -eq 0) {'00000'} elseif ($raw -match '(?:ERROR|FATAL):\s+([0-9A-Z]{5}):') {$Matches[1]} else {'DESCONOCIDO'}
        if ($state -ne $expected -or ($value -and $raw -ne $value)) {
            throw "$Fase $id esperaba $expected y obtuvo $state"
        }
        Write-Output "PERMISO|$Fase|$id|$state|APROBADA"
    }
} finally {
    $env:PGPASSWORD = $adminPassword
}
