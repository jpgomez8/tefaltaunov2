# Diseño Y02

Registro sin identidad previa. Validar el DTO y normalizar correo. Derivar Argon2id antes de llamar a una operación de alta con atributos permitidos y defaults del catálogo. Registrar el alta como evento sin actor autenticado. La verificación de correo queda pendiente.

Login. Un rol dedicado consulta únicamente el verificador asociado al correo. Nest verifica Argon2id, incluido un verificador ficticio para cuentas ausentes. El emisor confirma que el verificador observado sigue vigente y emite una credencial opaca nueva de 256 bits. PostgreSQL guarda SHA-256 con prefijo de versión. El rol dedicado es la frontera de confianza de la verificación Argon2id y se aísla del pool de negocio. La sesión tiene 8 horas de vigencia absoluta. Un nuevo login reemplaza la cookie y revoca la sesión presentada si pertenece a la misma cuenta y aún no fue revocada.

Operaciones autenticadas. Cada operación PostgreSQL resuelve la credencial dentro de la transacción y toma un bloqueo sobre la sesión y la cuenta cuando escribe. El UUID del actor sale de esa resolución. No se hereda identidad de una solicitud o transacción anterior. C012 y su pool mantienen sus permisos. Los roles de conexión y ejecución quedan registrados por el trigger de auditoría vigente. Los eventos registran identificadores y acciones, sin cuerpos ni verificadores.

Navegador. Angular consume rutas relativas al mismo origen. Primero GET /api/v1/auth/csrf. Envía X-XSRF-TOKEN en POST y PATCH. Se verifica firma, cookie y Origin exacto. La firma se vincula a la cookie de sesión actual. Volver a solicitar CSRF después de login y logout. La cookie de sesión es HttpOnly, SameSite=Lax, host-only, Path=/api/v1 y Secure en producción. XSRF-TOKEN tiene Path=/ para Angular. Los tokens tienen duración limitada. El login puede devolver una ruta interna validada de futura invitación, sin emitir redirecciones HTTP.

La migración propone acceso exclusivo por funciones y se prueba en un contenedor desechable. F-09 y B-N01 mantienen pendientes las verificaciones de los comandos de negocio y la coordinación con AuditModule.
