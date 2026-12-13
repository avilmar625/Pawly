# Pawly API — Cloudflare Workers Free

Backend de confianza de Pawly para notificaciones FCM, avisos de mascotas perdidas, moderación de lugares y descubrimiento privado de contactos. No utiliza Firebase Cloud Functions ni Firebase Storage.

## Estado de despliegue

- El Worker y sus pruebas están versionados en este repositorio.
- **Todavía no está desplegado en una cuenta de Cloudflare.** La conexión real requiere que el propietario inicie sesión en Cloudflare y configure los secretos indicados abajo.
- La app solo utilizará este backend cuando `PAWLY_BACKEND_URL` apunte a la URL real del Worker.
- No se han añadido credenciales privadas a GitHub ni a la app.

## Transición de App Check

Rellena `APP_CHECK_APP_IDS` con los ID de las aplicaciones del entorno antes de desplegar. En `enforce` una lista vacía genera un evento `app_check_config` y una respuesta HTTP 503. Una solicitud sin acreditación válida con el entorno configurado recibe 401. El comando `npm test` comprueba las once rutas POST y sus transportes nativos. iOS usa diez rutas (la verificación PNV es de Android) y Android usa diez (la consulta de relaciones del Worker es de iOS).

Durante la transición de producción conserva `monitor`. En Cloudflare Workers Logs revisa los eventos `app_check` y compara los resultados `verified`, `missing` e `invalid`. En Firebase → App Check → Firestore consulta el porcentaje de solicitudes verificadas. Antes de pasar a `enforce`, comprueba una subida y una operación JSON de cada cliente Release en dispositivo, y observa al menos siete días de tráfico representativo con un mínimo del 99 % verificado en ambos servicios. Si las versiones aún admitidas siguen generando fallos legítimos, conserva el modo de observación hasta corregirlos. Con poco tráfico, usa pruebas controladas de ambos clientes y espera datos representativos antes de bloquear versiones anteriores. El cambio del Worker y el de Firestore se aplican por separado. Ante una regresión, vuelve a `monitor` y desactiva la obligatoriedad de Firestore mientras investigas.

## Funciones del Worker

- Verifica Firebase ID tokens y exige correo verificado.
- Comprueba en Firestore el origen de likes, comentarios y follows; respeta bloqueos, idempotencia y tokens FCM.
- Para mensajes, valida pertenencia a la conversación y existencia del mensaje; envía un aviso sin incluir el contenido privado.
- Envía alertas de mascotas perdidas por radios voluntarios de 5, 10 o 20 km, con coordenadas aproximadas y paginación.
- Limita cada ejecución de alertas para respetar el máximo de 50 subpeticiones externas por invocación en Workers Free.
- Recibe propuestas de lugares verificadas, limita a una propuesta diaria por cuenta y las guarda como `pending`.
- Verifica tokens Firebase Phone Number Verification (PNV), extrae el número verificado en el servidor y crea un índice HMAC. Nunca guarda números en claro.
- Permite activar/desactivar voluntariamente la búsqueda por teléfono.
- Busca hasta 30 contactos por lote, máximo 3 lotes diarios por cuenta y 10 coincidencias devueltas. Respeta bloqueos en ambos sentidos.
- Los documentos `phoneDirectory` y `phoneDiscoveryLimits` solo son accesibles para el backend con cuenta de servicio; las reglas de Firestore niegan el acceso directo desde el cliente.
- Devuelve asistentes a eventos solo a la persona organizadora mediante `POST /v1/events/attendees`, pagina 12 por petición y filtra bloqueos en ambos sentidos.

## Límites del plan gratuito

Workers Free incluye 100.000 peticiones al día, 10 ms de CPU por petición y 50 subpeticiones externas por invocación. El flujo de contactos se mantiene por debajo de ese máximo: consulta privada, reserva de cuota, una consulta por hashes y hasta diez candidatos con comprobación de bloqueo. Las cuotas de Firestore y FCM son independientes.

## Tamaño y reintentos de las subidas

Pawly acepta hasta 8 MiB por imagen y 40 MiB (41 943 040 bytes) por vídeo. El Worker comprueba el tipo y la firma del archivo, cuenta los bytes y transmite el contenido por fragmentos. Si se declara `Content-Length`, exige que la cantidad recibida coincida. También admite transferencias sin tamaño declarado. El exceso de tamaño devuelve 413 y un tipo o cabecera de archivo incompatible devuelve 415. Un corte durante la transferencia o una respuesta no verificable de Cloudinary devuelve 502. El cliente solo debe publicar la URL tras recibir un recibo válido. Un reintento completo obtiene su propio identificador. Si la respuesta se pierde después de aceptar Cloudinary los bytes, puede quedar un archivo sin referencia bajo el prefijo del titular; el borrado de cuenta también recorre ese prefijo.

En un dominio Cloudflare Free el máximo de entrada de la plataforma es 100 MB. Workers Free dispone de 128 MB de memoria por isolate y 10 ms de CPU por petición. Una carga de 40 MiB entra dentro del límite de entrada, pero sigue dependiendo del tiempo de CPU, la red y la cuota del proveedor. Al superar el límite de entrada Cloudflare puede devolver 413 antes de invocar el Worker. Ensaya un vídeo real de ese tamaño en staging y revisa errores de recursos y memoria del Worker. [Límites de Cloudflare](https://developers.cloudflare.com/workers/platform/limits/)

## Configuración y despliegue

Usa el Worker de staging con su propio proyecto Firebase y sus credenciales de Cloudinary. El despliegue valida los ID de las aplicaciones registradas. El plan gratuito y los pasos de instalación, operación y restauración están en la [guía de configuración por entorno](../../docs/IOS_FASE2_OPERACIONES.md).

## Verificación telefónica sin costes sorpresa

- Para pruebas locales, genera un token SIM-less en Firebase Console → Security → Phone Verification → Testing y guárdalo en `local.properties` como `FPNV_TEST_TOKEN=...`. El token dura 7 días, no requiere SIM ni facturación y solo sirve para probar el flujo con un número ficticio.
- En debug, la app usa ese token solo si está configurado. En release el token siempre se compila vacío.
- La verificación real de Firebase PNV en producción es facturable. Por decisión del proyecto, `PHONE_VERIFICATION_PRODUCTION_ENABLED` permanece en `false`; no se inicia una verificación real ni se generan cargos.
- Si en el futuro se autoriza explícitamente el coste, se podrá habilitar en `local.properties` con `PHONE_VERIFICATION_PRODUCTION_ENABLED=true` en una build release. El Worker seguirá rechazando tokens de prueba.
- La búsqueda solo funciona si el usuario verifica su propio número y activa el consentimiento. El otro usuario también debe haberlo activado. La app consulta el número seleccionado en el selector de Android; no lee ni sube toda la agenda.

## Lugares de la comunidad

La app llama a `POST /v1/community-places`. El Worker verifica la cuenta, valida nombre/categoría/dirección/coordenadas y limita el envío a una propuesta diaria. Se crea como `pending`; el equipo moderador decide aprobar o rechazar. El autor puede editar y eliminar su propuesta aprobada o pendiente y denunciar lugares de otros usuarios.

La configuración gratuita deja desactivada la eliminación mediante TTL.

## Eventos y privacidad

La inscripción a eventos sigue disponible. El documento de inscripción individual solo puede consultarlo su propietario; Firestore niega la enumeración directa. La lista se consulta mediante el Worker, que verifica que el solicitante sea el organizador, pagina 12 asistentes por petición y filtra los bloqueos en ambos sentidos. Así se mantiene por debajo del límite de 50 subpeticiones externas de Workers Free.

## Eliminación de cuenta

El cron procesa los trabajos confirmados por lotes. La prueba de integración verifica la espera de 65 minutos, el borrado en Auth y Firestore, y la conservación de datos de terceros. [Operación del borrado](../../docs/IOS_FASE1_PUBLICACION.md)

## Solicitud pública de eliminación de cuenta

El Worker sirve `GET /delete-account` y `HEAD /delete-account` desde los assets públicos antes de la validación de App Check. Usa el mismo `SUPPORT_EMAIL` que `/privacy`. Un contacto ausente o inválido devuelve 503. Esta página permite iniciar la solicitud por correo. El equipo debe comprobar la titularidad antes de tramitarla. El enlace por sí solo no ejecuta el borrado.

Después de desplegar primero en staging, comprueba la página en una ventana privada sin iniciar sesión y prueba el enlace de correo con el buzón del entorno. Repite en producción tras aprobar el despliegue. En Play Console, en Seguridad de los datos, usa la URL HTTPS pública de producción terminada en `/delete-account`. Consulta los [requisitos de Google Play](https://support.google.com/googleplay/android-developer/answer/13327111?hl=es).
