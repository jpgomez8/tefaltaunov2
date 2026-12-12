# Contrato de integración Y02

| Ruta | Éxito | Permiso |
| --- | --- | --- |
| GET /api/v1/auth/csrf | 200, cookie XSRF-TOKEN | Mismo origen para uso desde Angular |
| POST /api/v1/auth/registro | 201 | CSRF y origen exacto |
| POST /api/v1/auth/login | 200, cookie de sesión | CSRF, origen y credenciales |
| POST /api/v1/auth/logout | 204 | CSRF, origen y sesión |
| GET /api/v1/usuarios/me | 200 | Sesión válida |
| PATCH /api/v1/usuarios/me | 200 | CSRF, origen y sesión |
| GET /api/v1/usuarios/:id/nombre-publico | 200 | Sesión válida, respuesta solo con nombre público |

La consulta de identidad se concentra en usuarios/me. El perfil permite nombres, apellidos, nombre público y teléfono propio. El alta devuelve un resultado genérico y el correo duplicado devuelve 409. Login devuelve un único 401 para credenciales erróneas, cuenta inexistente o inactiva. La verificación de correo, el cambio de contraseña y la retención quedan por acordar. Expiración absoluta a ocho horas, sin renovación automática. La expiración excluye la fila de nuevas operaciones, conservando registros históricos.

Angular debe usar URLs relativas y enviar el encabezado X-XSRF-TOKEN a partir de su cookie de mismo nombre. Obtener un nuevo token tras cambiar de sesión. AUTH_ORIGIN es el origen exacto visible por el navegador. AUTH_CSRF_KEY se suministra como 32 bytes hexadecimal desde el gestor de secretos. Secure se exige en producción y se habilita en desarrollo con origen HTTPS. El entorno local HTTP se limita a loopback. Las cookies son host-only. Para un proxy inverso, configurar HTTPS, HSTS y límites equivalentes. El backend ignora X-Forwarded-For con la configuración actual. Antes de habilitar proxies de confianza, fijar saltos o redes concretas y bloquear encabezados reenviados desde el cliente. El límite actual por IP y proceso no coordina réplicas.

Usar SessionGuard antes de CurrentProfile o ResourceAuthorizationGuard. RequireResource combina la identidad verificada con hechos cargados desde persistencia por el adaptador explícito del dominio. Propietario y participante son relativos al encuentro. Moderación exige el rol del catálogo y ámbito permitido. Una futura escritura debe revalidar autorización y sesión en la misma transacción, sin confiar en los hechos precargados por HTTP. Los módulos de Jean Paul deben reutilizar este contrato.

## Matriz PostgreSQL

| Rol | C013 | Tablas |
| --- | --- | --- |
| comunidad_deportiva_app | Conserva consultar_cupos_publicados(uuid) en public | Sin acceso directo |
| salepichanga_auth_gateway | CONNECT, USAGE de sp_auth y EXECUTE de siete funciones públicas del subsistema | Sin acceso directo |
| salepichanga_auth_executor | NOLOGIN, propietario del esquema y las funciones | Columnas explícitas para alta/perfil, sesiones e INSERT de metadatos de auditoría |
| PUBLIC | Sin acceso a sp_auth | Se conservan ACL de C012 |

La aplicación nunca usa postgres. El gateway dedicado es el componente de confianza para Argon2id. Quien controle sus credenciales de PostgreSQL puede invocar la consulta de verificadores y la emisión inicial. Gestionarlo como un secreto independiente y no compartirlo con el pool de negocio. La prueba vinculada al verificador solo detecta que cambió entre verificación y emisión. Los comandos con sesión validan en PostgreSQL el secreto opaco, vigencia, estado de la cuenta y actor. El sistema evita GUC de identidad. No activar logs de parámetros SQL para este pool.

La reversión retira funciones y privilegios sin borrar registros. La reaplicación recrea el rol gateway sin contraseña, que se debe aprovisionar mediante un operador antes de activar el subsistema. Si se desea invalidar las sesiones vigentes durante una intervención, se requiere una decisión operativa explícita. Los eventos AUTH_* se insertan en la transacción de su operación y el trigger existente registra los roles técnicos. La atribución para comandos de negocio y el AuditModule definitivo siguen pendientes.

## Ejecución

El backend carga Y02 al suministrar DATABASE_AUTH_URL, AUTH_ORIGIN y AUTH_CSRF_KEY juntos. Sin esas variables, el backend conserva el contrato de Y01 y las operaciones que requieren el gateway quedan indisponibles. El arnés lanza pruebas con credenciales efímeras de un contenedor desechable identificado por etiqueta y puerto separado.
