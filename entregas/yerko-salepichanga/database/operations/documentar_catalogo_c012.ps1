param(
    [Parameter(Mandatory)][string]$Inventario,
    [Parameter(Mandatory)][string]$Salida
)
$ErrorActionPreference = 'Stop'
$catalog = @{}
Import-Csv -LiteralPath $Inventario | ForEach-Object { $catalog[$_.seccion] = $_.resultado | ConvertFrom-Json }
if ($catalog['04_tablas'].Count -ne 12 -or $catalog['08_funciones'].Count -ne 24 -or
    $catalog['09_triggers'].Count -ne 26) { throw 'Inventario distinto de C012' }

$purpose = @{
    actividades='Catálogo de actividades deportivas'; asistencias='Registro y resolución de asistencia por inscripción'
    auditoria='Historial de eventos, valores previos y nuevos, y roles técnicos'; comunas='Catálogo territorial de comunas'
    encuentros='Convocatoria, capacidad y horario del encuentro'; inscripciones='Participación de usuarios en encuentros'
    lugares='Ubicaciones de práctica con referencia territorial'; reconfirmaciones='Respuesta de una inscripción a una revisión de horario'
    reportes='Reportes de incidentes y su resolución'; reprogramaciones='Historial de revisiones de horario'
    sesiones='Verificadores de sesión y su ciclo de vida'; usuarios='Cuenta, perfil y estado del usuario'
}
$rules = @{
    actividades='Nombres y estados del catálogo; consultar restricciones'; asistencias='Única por inscripción; inscripción confirmada vigente y encuentro finalizado'
    auditoria='Entradas históricas sin actor conservadas; C010 registra roles técnicos'; comunas='Catálogo de referencia; procedencia histórica de valores no confirmada'
    encuentros='Ciclo validado por trigger; capacidad positiva y fechas coherentes'; inscripciones='Identidad inmutable; capacidad y transiciones verificadas'
    lugares='Cada lugar referencia su comuna según el catálogo'; reconfirmaciones='La inscripción y la revisión deben corresponder al mismo encuentro'
    reportes='Resolución y alcance según reglas de estado'; reprogramaciones='Revisión histórica y límite de reservas; conserva fecha anterior y nueva'
    sesiones='Verificador único; expiración posterior a creación; autenticación depende del emisor'; usuarios='Identidad de cuenta única según índices y restricciones'
}
$sensitive = 'email|telefono|password_hash|token_hash|direccion_ip|user_agent|instrucciones_privadas|descripcion|observaciones|motivo|mensaje|resolucion|datos_anteriores|datos_nuevos|nombres|apellidos'
$tables = foreach ($table in ($catalog['04_tablas']|Sort-Object tabla)) {
    $name = $table.tabla
    $columns = foreach ($col in ($catalog['05_columnas']|Where-Object tabla -eq $name|Sort-Object posicion)) {
        [ordered]@{columna=$col.columna;tipo=$col.tipo;nullable=(-not $col.not_null);valor_o_expresion=$col.expresion;
            identidad=$col.identidad;generada=$col.generada;sensible_o_texto_libre=($col.columna -match $sensitive);acl_columna=$col.acl}
    }
    [ordered]@{tabla=$name;proposito=$purpose[$name];reglas=$rules[$name];propietario=$table.propietario;
        acl=$table.acl;rls=$table.rls;columnas=@($columns);
        restricciones=@($catalog['06_restricciones']|Where-Object tabla -eq $name);
        indices=@($catalog['07_indices']|Where-Object tabla -eq $name);
        triggers=@($catalog['09_triggers']|Where-Object tabla -eq $name)}
}
$tables | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Salida 'diccionario_c012.json') -Encoding utf8

$edges = foreach ($fk in ($catalog['06_restricciones']|Where-Object tipo -eq f)) {
    if ($fk.definicion -notmatch '^FOREIGN KEY \(([^)]+)\) REFERENCES public\.([a-z_]+)\(([^)]+)\)') {
        throw "No se pudo interpretar $($fk.nombre)"
    }
    $childCols = @($Matches[1] -split ', ')
    $parent = $Matches[2]
    $parentCols = @($Matches[3] -split ', ')
    $nullable = @($catalog['05_columnas'] | Where-Object {
        $_.tabla -eq $fk.tabla -and $_.columna -in $childCols -and -not $_.not_null
    }).Count -gt 0
    $unique = @($catalog['06_restricciones'] | Where-Object {
        if ($_.tabla -ne $fk.tabla -or $_.tipo -notin 'p','u' -or $_.definicion -notmatch '\(([^)]+)\)') { return $false }
        -not @(Compare-Object ($Matches[1] -split ', ') $childCols).Count
    }).Count -gt 0
    [pscustomobject]@{nombre=$fk.nombre;hija=$fk.tabla;padre=$parent;columnas_hija=$childCols;
        columnas_padre=$parentCols;opcional=$nullable;hija_unica=$unique}
}
if (@($edges).Count -ne 22) { throw 'Faltan relaciones referenciales' }
$mermaid = @('erDiagram')
foreach ($table in $tables) {
    $name = $table.tabla
    $pk = @($table.restricciones | Where-Object tipo -eq p)
    if ($pk.Count -ne 1 -or $pk[0].definicion -notmatch '^PRIMARY KEY \(([^)]+)\)') { throw "No se encontró PK de $name" }
    $pkColumns = @($Matches[1] -split ', ')
    $fkCols = @($edges | Where-Object hija -eq $name | ForEach-Object columnas_hija | Sort-Object -Unique)
    $mermaid += "    $name {"
    foreach ($col in ($table.columnas | Where-Object {$_.columna -in $pkColumns -or $_.columna -in $fkCols})) {
        $keys = @()
        if ($col.columna -in $pkColumns) {$keys += 'PK'}
        if ($col.columna -in $fkCols) {$keys += 'FK'}
        $type = $col.tipo -replace '[^a-zA-Z0-9_]','_'
        $mermaid += "        $type $($col.columna) $($keys -join ',')"
    }
    $mermaid += '    }'
}
foreach ($edge in ($edges | Sort-Object hija,nombre)) {
    $left = if ($edge.opcional) {'o|'} else {'||'}
    $right = if ($edge.hija_unica) {'o|'} else {'o{'}
    $mermaid += "    $($edge.padre) $left..$right $($edge.hija) : ""$($edge.nombre)"""
}
$mermaid | Set-Content -LiteralPath (Join-Path $Salida 'modelo_c012.mmd') -Encoding utf8

$operationNotes = @{
    actualizar_fecha_modificacion='Actualiza la marca de modificación de las filas.'
    asignar_encuentro_reconfirmacion='Deriva encuentro para la FK compuesta.'
    auditar_revision_horario='Registra revisiones y respuestas, excluye motivo y estado técnico de aplicación.'
    cancelar_encuentro='Bloquea el encuentro y cancela conforme a estado y fechas. Reintento al estar cancelado conserva el resultado.'
    cancelar_inscripciones_encuentro='Cancela inscripciones activas y actualiza solicitudes de reconfirmación.'
    cerrar_convocatoria='Bloquea el encuentro y vence pendientes, con reintento idempotente.'
    confirmar_inscripcion='Bloquea encuentro antes de inscripción. Valida organizador, ventana y cupos.'
    consultar_cupos_publicados='Única consulta ejecutable por app. NULL para no publicado o inexistente. Sin datos privados.'
    dar_baja_inscripcion='Bloquea encuentro antes de inscripción; conserva trazabilidad de la baja.'
    finalizar_encuentro='Finaliza a partir del término y conserva resultado en reintento.'
    publicar_encuentro='Publica antes del cierre e inicio; reintento con estado publicado.'
    rechazar_escritura_repeatable_read='Rechaza escrituras en cinco tablas críticas bajo REPEATABLE READ.'
    registrar_auditoria='Registra INSERT, UPDATE y DELETE; excluye campos sensibles según el cuerpo.'
    registrar_contexto_tecnico='Registra session_user y current_user; no atribuye usuario final.'
    reprogramar_encuentro='Bloquea encuentro. Crea revisión y solicitudes con clave idempotente y plazo de reserva.'
    responder_reconfirmacion='Bloquea encuentro; aplica respuesta vigente y conserva el resultado de una respuesta terminal.'
    validar_asistencia='Bloquea encuentro. Exige finalización e inscripción confirmada vigente.'
    validar_capacidad_encuentro='Valida capacidad y vacantes frente a confirmaciones vigentes.'
    validar_ciclo_encuentro='Protege transiciones, fechas y horario con confirmaciones.'
    validar_cupo_inscripcion='Protege identidad, metadatos, transiciones y cupo. UPDATE intenta lock del encuentro con NOWAIT.'
    confirmacion_vigente='Evalúa la revisión y respuesta más reciente de la inscripción.'
    obtener_cupos_disponibles='Saldo físico de un encuentro existente; NULL para inexistente.'
    obtener_cupos_efectivos='Saldo de postulaciones condicionado a convocatoria y reservas.'
    reconfirmaciones_pendientes='Detecta reconfirmaciones pendientes con reserva vigente.'
}
$functions = foreach ($fn in ($catalog['08_funciones']|Sort-Object firma)) {
    $name = ($fn.firma -replace '^public\.','') -replace '\(.*$',''
    $first = ($fn.definicion -split '\r?\n')[0]
    $return = [regex]::Match($fn.definicion,'(?m)^\s*RETURNS (.+)$').Groups[1].Value.Trim()
    $refs = @([regex]::Matches($fn.definicion,'\bpublic\.([a-z_][a-z_0-9]*)') |
        ForEach-Object {$_.Groups[1].Value} | Where-Object {$_ -ne $name} | Sort-Object -Unique)
    $states = @([regex]::Matches($fn.definicion,"ERRCODE\s*=\s*'([A-Z0-9]{5})'") |
        ForEach-Object {$_.Groups[1].Value} | Sort-Object -Unique)
    if ($fn.definicion -match 'RAISE EXCEPTION' -and 'P0001' -notin $states) { $states += 'P0001 (para RAISE EXCEPTION sin código)' }
    if ($fn.definicion -match 'NOWAIT') {$states += '55P03'}
    if ($fn.definicion -match '\bforeign_key_violation\b') {$states += '23503'}
    [ordered]@{firma=$fn.firma;declaracion=$first;retorno=$return;proposito=$operationNotes[$name];
        propietario=$fn.propietario;security_definer=$fn.security_definer;search_path=$fn.search_path_explicito;
        ejecutable_app=$fn.app_execute;acl=$fn.acl;referencias_textuales=$refs;sqlstate_identificados=$states;
        triggers_vinculados=@($catalog['09_triggers']|Where-Object funcion -eq $fn.firma|Select-Object -ExpandProperty nombre);
        definicion=$fn.definicion}
}
$doc=[ordered]@{
    nota="Las referencias textuales complementan las dependencias declaradas y el SQLSTATE puede incluir errores heredados de tablas y funciones. La aplicación solo ejecuta la consulta C009."
    funciones=@($functions);triggers=@($catalog['09_triggers']|Sort-Object tabla,nombre);relaciones=@($edges)
}
$doc | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Salida 'funciones_y_triggers_c012.json') -Encoding utf8
Write-Output '12 tablas; 22 relaciones; 24 funciones; 26 triggers'
