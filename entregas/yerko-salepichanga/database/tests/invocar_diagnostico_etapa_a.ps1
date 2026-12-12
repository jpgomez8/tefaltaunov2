param(
    [switch]$SolicitarContrasena,
    [string]$DirectorioBin = 'C:\Program Files\PostgreSQL\18\bin'
)

$ErrorActionPreference = 'Stop'
$psql = Join-Path $DirectorioBin 'psql.exe'
$sql = Join-Path $PSScriptRoot 'etapa_a_diagnostico.sql'
$modoAutenticacion = if ($SolicitarContrasena) { '-W' } else { '-w' }
$conexion = 'host=127.0.0.1 port=5432 dbname=salepichanga_db user=postgres connect_timeout=5'

# El informe puede incluir definiciones privadas. Guárdelo fuera del repositorio.
& $psql -X $modoAutenticacion -v ON_ERROR_STOP=1 --csv -q -d $conexion -f $sql
exit $LASTEXITCODE
