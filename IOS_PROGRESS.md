# Seguimiento de Pawly iOS

La rama de entrega es `codex/ios-auditoria-integral-2026-11`, desde `bcc39e10`. La [matriz de los 22 requisitos, arquitectura y pruebas pendientes](ios/AUDITORIA_2026_11.md) recoge el detalle por módulo.

| Bloque | Estado | Evidencia y siguiente acción |
|---|---|---|
| Interfaz, agenda, mapas, perfiles, copias y siete idiomas | Implementado con las salvedades de la matriz | 18 commits hasta `4cf35f0d`. Debug y Release para simulador. Cinco pruebas Swift autónomas, 552 claves por idioma, 23 casos de reglas y 50 casos del Worker. |
| Navegación y copias con Firebase local | Verificado en el iPhone 17e simulado | Cuatro XCTest completados tras integrar multimedia, incluidos cambio de mascota y lengua, conservación del calendario, ojo de contraseña y restauración repetida con datos modificados. |
| CI en macOS alojado | Compilación y cuatro de cinco XCTest verificados en la revisión anterior | En [GitHub](https://github.com/avilmar625/Pawly/actions/runs/45824918281) pasaron compilación, localización, reglas en su flujo separado, Worker y los casos de copias, chat, multimedia y contraseña. El toque en Agenda falló en el iPhone alojado. Se amplió el área táctil a 44 puntos, se verifica que la sesión persiste después de reabrir la app y se comprueba que Agenda admite interacción antes de tocarla. La prueba corregida pasó localmente. Los indicadores de abajo muestran el resultado de la última revisión. |
| Multimedia | Integración local verificada | La prueba pasó en iPhone simulado. Una imagen PNG se prepara como JPEG y una muestra de cabecera MP4 recorre el transporte controlado. El emulador Firestore conserva dos índices con URL, tipo y propietario. El contrato rechaza hosts, cuentas y carpetas distintos. La red de Cloudinary y la captura física quedan pendientes. |
| Icono de instalación | Implementado y verificado | Huella oficial de Android, tres PNG de 1024 px. El plist instalado declara AppIcon para iPhone/iPad. El catálogo compilado identifica las variantes principal opaca, oscura transparente y tintada monocroma. Verificado visualmente en la pantalla de inicio del iPhone 17e simulado. |
| Mensajería | Historial recuperable y prueba integrada superada | Se cargan bloques de 200 a petición. El mensaje entrante sigue activando el desplazamiento con la ventana llena. Los acuses se limitan a los mensajes recibidos y cargados. El iPhone simulado verificó el orden, el reemplazo de un mensaje en la ventana y la recuperación del historial con el SDK y las reglas reales en el emulador. |
| Idiomas y accesibilidad | Catálogos verificados con Xcode | 658 claves por idioma. Se comprueban 392 literales directos, 68 opciones de menús y las 498 claves emitidas por el compilador local, incluidas interpolaciones, diálogos y etiquetas de VoiceOver. Las rutinas muestran los nombres de los días en el idioma activo y mantienen el identificador semanal compartido con Android. |
| Firma gratuita en iPhone | Corregido | La versión anterior pedía Push Notifications al firmar con Personal Team. Debug y Release conservan el bundle ID y omiten APNs. El registro automático de FCM está desactivado. El binario Debug para iPhone se compiló y se firmó con el equipo personal seleccionado en el proyecto del usuario. La firma real conserva el mismo identificador y no incluye APNs. El ajuste de avisos y su presentación siguen disponibles para recordatorios locales. |
| Validación externa | Pendiente | Cámara y micrófono físicos, presets Cloudinary de staging, Google OAuth, correo, recordatorios locales, dos dispositivos Android/iOS y servicios efectivos de eliminación de cuenta. |

**Siguiente paso.** Para la validación externa, usar un iPhone y cuentas de staging para cámara, OAuth, avisos locales y sincronización con Android. Conservar los datos de producción. La matriz enlazada identifica también el trabajo de producto pendiente.


**Estado de la rama en GitHub.** Los indicadores se actualizan tras el push que toca la app. [![iOS CI](https://github.com/avilmar625/Pawly/actions/workflows/ios.yml/badge.svg?branch=codex%2Fios-auditoria-integral-2026-11)](https://github.com/avilmar625/Pawly/actions/workflows/ios.yml?query=branch%3Acodex%2Fios-auditoria-integral-2026-11) · [![Reglas Firestore](https://github.com/avilmar625/Pawly/actions/workflows/pawly-validation.yml/badge.svg?branch=codex%2Fios-auditoria-integral-2026-11)](https://github.com/avilmar625/Pawly/actions/workflows/pawly-validation.yml?query=branch%3Acodex%2Fios-auditoria-integral-2026-11)

## Ampliación de Comunidad y multimedia

| Bloque solicitado | Estado y evidencia |
|---|---|
| 1. Mensajes, Más, cartel y zona | Implementado. El avatar consulta el perfil permitido mientras está visible y muestra iniciales si es privado o inaccesible. Más usa una lista sin el margen superior de la primera sección agrupada. El cartel se genera con el nombre, datos disponibles y consentimiento para el contacto. Se puede previsualizar y enviar como imagen a la hoja nativa, con acciones de guardado e impresión según el dispositivo. El mapa muestra un marcador redondeado y abre Apple Maps. El icono y la firma gratuita ya están verificados. |
| 2. Visor multimedia | Incorporado a publicaciones, mensajes, Diario, historial de cuidados, eventos, perfil público/editor y cartel. Pantalla completa con cierre, páginas, zoom y desplazamiento. El vídeo carga el reproductor nativo al abrir, pausa al salir y ofrece reintento. El visor limita la resolución de las imágenes decodificadas y cancela la carga al cerrar. |
| 3. Búsqueda y filtros de Comunidad | Implementado. La búsqueda por palabras o frase usa el índice de términos de toda la colección, con normalización de acentos, cursor y páginas de 40. Un @usuario exacto consulta la reserva de nombre y el índice de autor. El menú combina antigüedad, Me gusta o comentarios, categoría, seguidos y tipo de adjunto. Avatar y nombre abren el perfil autorizado. |
| 4. Respuestas a comentarios | Implementado. Respuesta directa, dos niveles visuales, contador atómico, plegado, paginación y una notificación al destinatario. Los clientes antiguos pueden leer el texto en su lista plana. Desplegar reglas, índice comments y Worker para habilitar las respuestas. |
| 5. Eventos | Implementado. Crear y editar con foto o vídeo, cámara, galería y visor. Solo el organizador puede editar. El selector admite GPS a petición, búsqueda, ajuste del punto y geocodificación inversa. Filtros de fechas, autoría, seguidos, interés, zona y distancia. Consulta paginada de 30 con orden por fecha, creación o participación. La distancia se calcula localmente sobre las páginas cargadas. |
| 6. Vídeos de mascotas perdidas | Implementado. Adjuntar, sustituir y retirar foto o vídeo al crear o editar avisos propios; los eventos y los avisos limitan el vídeo a 60 segundos y 40 MB. El cartel puede incluir un fotograma. El mapa de la publicación carga la celda aproximada guardada o localiza el texto público de la zona. Una edición de la zona deja de usar la celda anterior. |
| 7. Compartir perfil | Implementado desde Más y perfiles públicos. Permite seleccionar conversaciones, seguidores, seguidos y contactos elegidos de forma explícita. Busca por nombre o @usuario; la tarjeta interna abre el perfil según los permisos vigentes. Compartir externo exporta el nombre y el identificador público. |
| 8. Integración | Compilación Debug y prueba UI del mapa superadas en el simulador. Catálogos de siete idiomas y 518 claves extraídas por Xcode comprobados. El despliegue de staging y las pruebas físicas se detallan en la guía enlazada más abajo. |

**Comprobación manual del bloque 1.** Abrir Más con texto grande. Cambiar la foto de un perfil público desde otra cuenta y comprobar el avatar en Mensajes y la cabecera. Repetir con un perfil privado. Crear un cartel con y sin contacto, guardarlo o imprimirlo desde Compartir y abrir la zona aproximada en Mapas.

**Prueba manual del visor.** Abrir una galería de Diario por la segunda foto, ampliar, desplazar y pasar de página. Reproducir y adelantar un vídeo en chat, cerrar y comprobar que cesa el sonido. Repetir sin conexión. Validada la sintaxis Swift y la paridad de catálogos. Bloque anterior d37d2b58.

**Preparar la búsqueda en staging.** Publicar los índices con `firebase deploy --only firestore:indexes --project ID_DE_STAGING`. Para las publicaciones históricas o creadas con Android, instalar `google-cloud-firestore` en un entorno virtual y usar credenciales de administración de staging. Ejecutar `python tools/index_pawly_posts.py --project ID_DE_STAGING` para ver cuántos documentos requieren índice y repetir con `--apply` para escribir solo searchTokens. Las nuevas publicaciones iOS ya incluyen el índice. Para otros clientes, repetir con `--since 2026-11-26T00:00:00Z --apply`, usando una ventana que se solape con la ejecución anterior. La búsqueda textual incluye los documentos indexados y reconoce palabras completas. Los filtros adicionales se aplican por página; Cargar más sigue recorriendo la consulta aunque una página no contenga coincidencias. Sin indexación los posts antiguos siguen disponibles por fecha y autor. No se desplegó infraestructura.

**Comentarios.** Validada la sintaxis y los siete catálogos (678 claves). Se añadieron casos de reglas para hilos, destinatario falso y repetición del contador. Ejecutar junto con las reglas de eventos y mensajería. Probar con dos cuentas y un comentario antiguo. Commit anterior del muro 5c56034a.

**Eventos.** Validar en dispositivo permiso denegado y concedido, mover el mapa antes de confirmar, editar un evento con vídeo y comprobar que conserva asistentes. La consulta de asistencia individual se difiere al detalle o al filtro Me interesa. El Worker del bloque de comentarios a02e6859 pasó TypeScript y sus 50 pruebas. Para eventos se ampliaron las reglas y los índices de organizador.

**Avisos.** Comprobados los 700 textos de catálogo y la sintaxis de las vistas. Probar un aviso antiguo con foto, cambiar a vídeo desde el iPhone y abrir el mapa desde otra cuenta. Commit anterior de eventos 90c5b59b.

**Perfil y seguridad.** 26 pruebas de reglas pasaron en el emulador local demo-pawly, incluidas respuestas, notificaciones, edición de eventos y avisos, medios no registrados y tarjetas de perfil no públicas o bloqueadas. Pasaron también los 708 textos de los siete idiomas. El commit anterior de avisos es e3c6c1d0. Pendiente probar teléfonos reales y compartir entre Android e iOS. Siguiente corrección solicitada por Alex: selección del punto en el mapa incluso si la dirección no se resuelve.

**Corrección del mapa tras la prueba de Alex (27 de noviembre).** El botón del aviso y el de propuesta de lugar dependían del primer resultado de CLGeocoder. Si no había dirección, nunca se mostraba el mapa. Ahora el selector se abre de inmediato, también con el campo vacío. Acepta dirección, coordenadas o GPS voluntario, muestra coincidencias de MapKit y permite mover el punto manualmente. La confirmación no espera al servicio de direcciones. En el aviso se guardan dos enteros redondeados en la propia publicación, también cuando no se envía la alerta. Los avisos anteriores recuperan su celda o la zona del texto. Los eventos usan el mismo selector. El mapa de Explorar conserva la zona elegida al cargar las capas y permite centrar el GPS. El commit de compartir perfil es d90f2a46.

**Pruebas del mapa.** Pasaron el chequeo de tipos Swift con el SDK de iOS, la prueba Swift de coordenadas con coma decimal, límites y redondeo y el caso adicional de reglas (celda completa, precisión, categoría y límites). El recorrido visual del formulario con coordenadas está en PawlyPetNavigationUITests. Verificar en iPhone una dirección ambigua, denegar GPS, mover el mapa y abrir Mapas desde un aviso publicado.

**Resultado del recorrido real del mapa.** La prueba XCTest entró desde Más, abrió el aviso con la zona en blanco e introdujo 41.3874, 2.1686 sin conceder permiso de ubicación. Confirmó el centro y leyó 41.39, 2.17 en el formulario. Pasó en 41,6 segundos en el simulador iOS 27.2. Commit del mapa 3dc8589a.

**Notificaciones internas.** La respuesta y su aviso al destinatario se guardan en el mismo lote. La prueba específica del emulador pasó también al responder a otra respuesta y comprobar su destinatario. Tocar el aviso en iOS abre la publicación y destaca el comentario. Se comprobó el catálogo final de 716 claves.


**Entrega para Xcode del 27 de noviembre.** Los ocho bloques, los comandos de staging y el recorrido con dos cuentas están descritos en la [guía de pruebas de Comunidad y mapas](ios/COMUNIDAD_MULTIMEDIA.md). Commits de esta ampliación, en orden: d37d2b58, ce2f61ee, 5c56034a, a02e6859, 90c5b59b, e3c6c1d0, d90f2a46, 3dc8589a y b8470a14. No se desplegaron cambios en servicios reales. Quedan las pruebas de GPS y cámara en iPhone, staging con Android y los requisitos de distribución pública de la matriz anterior.

**GitHub Actions al entregar.** La validación de Firestore del commit del mapa pasó. iOS CI de ese commit seguía en curso. Para el último commit de código, la validación de Firestore estaba en ejecución e iOS CI estaba pendiente. La revisión e3c6c1d0 tenía un fallo de iOS CI. La prueba local del mapa se ejecutó sobre la corrección posterior. [Firestore del mapa](https://github.com/avilmar625/Pawly/actions/runs/45953269567) · [iOS CI del último cambio de código](https://github.com/avilmar625/Pawly/actions/runs/45953614522) · [Firestore del último cambio de código](https://github.com/avilmar625/Pawly/actions/runs/45953614539)

## Correcciones al editar la zona de un aviso

El autor puede fijar un nuevo punto desde Editar aviso o retirar la zona. La app escribe la celda aproximada de la publicación y la de su alerta activa en una transacción. Retirar la zona elimina las dos coordenadas y pausa la alerta. Una edición conserva el estado de avisos ya pausados y resueltos. Si el aviso antiguo carecía de alerta de proximidad, editar su mapa no crea una. El texto público conserva la línea Zona que utilizan Android y los avisos históricos. Si cambia a la vez el mismo dato en dos dispositivos, el editor conserva el borrador y permite cargar la última versión.

Pasaron las cuatro pruebas específicas de reglas sobre avisos y mapas en el emulador, la prueba Swift de lectura, sustitución y retirada de la zona, y los siete catálogos (719 claves). El siguiente paso de staging es publicar las reglas actualizadas antes de probar la edición con dos cuentas. La creación del aviso conserva su contrato anterior.

## Pruebas personales de Alex · nueva fase de experiencia de uso

| Encargo | Estado de esta ronda |
|---|---|
| Publicar, filtros, errores y visor | Se elimina el aviso fijo de correo. Las cuentas con correo registrado pueden crear posts con control de autor, medios registrados y una publicación por minuto antes de verificarse. Comentarios y operaciones sensibles conservan su autorización. Los filtros distinguen categoría y adjunto. El visor aplica su tema solo a su contenido. |
| Miniaturas | El componente común solicita un JPEG de hasta 640 px para vídeos públicos compatibles de Cloudinary. El indicador de reproducción sirve también para enlaces antiguos sin miniatura. |
| Permiso de respuesta | En el emulador pasó la operación completa de cuatro identidades distintas al responder a una respuesta, con rechazo del destinatario falso. El bloqueo observado en el dispositivo no se ha reproducido con las reglas de la rama. Es necesario desplegar las reglas e índices en el Firebase al que apunta el dispositivo. |
| Presentación | Calendario sin título interno y Recordatorios con un único indicador de autorización. Market reúne buscador y filtro, muestra el filtro activo y deja la explicación en Información. |
| Pendiente en esta ronda | Hoy, paseo y Diario con vídeo, Salud, selector común, contadores y visibilidad de identidades, menciones, ubicación de posts y chat, voz y protección de archivos privados, exploración y publicación de lugares, detalle del mapa y zona privada de suscripción. Música opcional al final. |

Dos pruebas nuevas de seguridad pasaron en demo-pawly. Para aplicar estos cambios en staging: firebase deploy --only firestore:rules,firestore:indexes --project ID_DE_STAGING. No hubo despliegue remoto. Probar reproducción, colores, publicación sin verificar y los controles compactos en Xcode.

**Hoy, Paseos, Diario y Salud.** Hoy reutiliza los cuidados recientes ya cargados y conserva la sección plegada. Los paseos permiten elegir mascota, consultar el punto guardado en Mapas y adjuntar fotos y vídeo. El Diario admite vídeo, búsqueda plegable y guardado desde la barra. Salud incorpora accesos desde las cabeceras, actuación pendiente con detalle, datos de emergencia disponibles y exportación con progreso. Pasaron el chequeo de tipos de iOS, 729 claves en siete idiomas y los casos Swift de carpetas y miniaturas. Desplegar las reglas para registrar pet-videos y diary-videos. En iPhone probar grabación, galería, cambio de mascota y exportación del PDF. Bloque anterior de publicación y visor en f862726e. Próximos bloques: asistentes, lugares, zona privada, selector común, Comunidad y chat.

**Asistentes y relaciones.** El Worker descartaba al propio organizador incluso si existía su asistencia. El listado ahora usa el documento real de inscripción, incluye al organizador inscrito, muestra avatares y separa total real y perfiles visibles. Seguidores y seguidos muestran una identidad mínima con privacidad bilateral. Un seguimiento unilateral no revela a una cuenta privada que no sigue al solicitante. Los totales propios se cuentan desde las relaciones. Al bloquear se descuenta el seguidor, y las reglas impiden repetir incrementos o decrementos sin cambiar la relación. Pasaron TypeScript, las cuatro pruebas del Worker de asistentes y relaciones, los dos casos específicos de reglas y 731 claves de traducción. Requiere reglas y Worker de staging. Probar paginación, perfil privado y tarjeta de evento en iPhone. Bloque anterior de cuidados fdb19146.

## Regresiones de la prueba personal · 27 de noviembre

Consulta de solo lectura al proyecto pawly-83dca. Release activa de Firestore del 24 de noviembre a las 12:03 UTC (ruleset fbf222dc-f992-4b51-9a77-75f4c142a577). Las reglas remotas prohíben toda actualización de comentarios, incluida la actualización atómica del contador raíz. Excluyen pet-videos y diary-videos del registro de propiedad. Las carpetas de fotos sí figuran en remoto. El fallo de una foto concreta requiere distinguir su carpeta, autenticación y respuesta de Firestore. La rama incorpora también la compatibilidad con posts históricos sin commentCount.

El proyecto tiene 5 índices compuestos de los 19 de firestore.indexes.json. Faltan, entre otros, conversations(participants ARRAY_CONTAINS, updatedAt DESC), users(isPublic ASC, displayName ASC) y comments(threadId ASC, createdAt ASC). Ya están definidos en Git. No hubo cambios remotos. Desde la copia actualizada, para publicar cuando Alex lo decida:

    cd /Users/alexvilarrubla/Documents/Pawly
    firebase deploy --only firestore:rules,firestore:indexes --project pawly-83dca
    npm --prefix backend/cloudflare-worker run deploy

Los índices deben terminar de construirse. No es necesario cambiar presets de Cloudinary para corregir este rechazo del registro en Firestore. El Worker es necesario para los listados de identidades y asistentes. En Salud y Más se quitó el contenedor horizontal que reducía toda la sección expandida al ancho restante de la cabecera. Cabecera, acción de añadir y filas tienen ahora áreas independientes. Validar con secciones largas y tamaño de letra grande en Xcode. Último bloque anterior beecc518.

**Multimedia y Hoy.** El Diario permite elegir hasta ocho fotos y ocho vídeos, con cuatro controles de cámara y galería en la misma fila. El historial y el visor mezclan ambos tipos. Se conserva videoUrl para lectores anteriores, y videoUrls para los ocho vídeos. Los paseos agrupan medios en la misma sección. Hoy muestra Actividad reciente incluso sin registros y permite registrar el primer paseo. El muro ofrece reproducción en la tarjeta y un control de pantalla completa, y conserva categoría, orden y búsqueda. Verificados los siete catálogos (734 claves); comprobar memoria, cámaras, reproducción y desplazamiento en el dispositivo. Commit anterior cf0ba36a.

**Explorar, mapa, alertas privadas y destinatarios.** Se publican directamente las aportaciones nuevas de cuentas verificadas con perfil activo. Se mantienen el límite diario, la moderación y las denuncias. Para nuevas aportaciones el identificador deriva del nombre y la zona para impedir duplicados concurrentes. Las anteriores conservan su estado. El formulario tiene barra superior. Las ideas abren una consulta de MapKit. El mapa destaca la selección y abre el detalle original de eventos y lugares. La suscripción privada muestra zona confirmada, fecha del servidor, progreso y error; el cálculo de la localidad usa las coordenadas redondeadas. Nuevo mensaje, compartir perfil y compartir mascota comparten búsqueda por usuario, seguidos y contactos opcionales. Compartir perfil añade conversaciones recientes. Los permisos de invitación y mensajería se comprueban al confirmar. Pasaron TypeScript, cuatro pruebas específicas de publicación de lugares y 738 claves en siete idiomas. Para el dispositivo se requiere desplegar el Worker, las reglas y los índices indicados arriba. Bloque anterior ebbb20b3.

**Mensajes y publicaciones.** El compositor admite mapa y notas AAC de hasta 60 segundos. Permite cancelar, enviar, reproducir y pausar. Las fotos, vídeos y notas nuevas de iOS van en fragmentos privados de Firestore, descargados al tocar y protegidos por participante, mensaje entregado y bloqueo bilateral. Los fragmentos pesan hasta 512 KiB y el máximo son 80 por archivo. Se excluye el contenido binario de los índices. Un fallo durante el envío intenta limpiar sus fragmentos. Un cierre forzado puede dejar fragmentos sin mensaje que son ilegibles; se documentó su limpieza administrativa. Android anterior puede leer el texto, los enlaces y el indicador de adjunto; reproducir el formato privado en Android requeriría una modificación de ese cliente. Las URL antiguas de Cloudinary mantienen su configuración histórica. La copia del iPhone apunta a pawly-83dca. El registro de medios distingue ahora los fallos de red y deja dominio y código de Firestore en el log Media, sin contenido personal.

La nueva publicación permite combinar foto y vídeo, elegir mascota o ninguna, añadir el punto elegido en Mapas y mencionar a una cuenta pública. Seleccionar una mención exige correo verificado. Su aviso interno y el post se escriben en el mismo lote. El selector compartido también busca por nombre visible. El chat conserva la posición al leer el historial y vuelve al final al enviar. En el dispositivo comprobar en particular el teclado, el micrófono, las interrupciones de audio, la transferencia de un vídeo largo y la recepción de una mención con dos cuentas.

Pasaron el chequeo de tipos Swift del SDK de iOS, las coordenadas y enlaces en Swift, los 749 textos en siete idiomas y nueve evaluaciones de reglas vía projects.test con identidades de prueba, sin despliegue ni emulador. El caso de integración de escritura de fragmentos quedó añadido para el workflow de Firestore. Música queda aplazada por requerir integración y credenciales de proveedor. No se han migrado medios históricos ni desplegado servicios. Si la copia del Mac carece de Wrangler, instalar una sola vez las dependencias fijadas con npm --prefix backend/cloudflare-worker ci antes del comando de despliegue. Bloque de exploración 92588132.

**Cierre de la ronda.** El commit eacf9de4 contiene los adjuntos privados de Mensajes y la publicación con mención y mapa. La última corrección exige que el cambio de inscripción y el contador de Eventos coincidan en la misma operación, también al retirar una inscripción histórica con contador cero. El cliente Android existente ya utiliza esa transacción. Pasaron los tres casos adicionales de reglas de asistencia y la validación sintáctica de los últimos cambios de interfaz. Agenda abre el calendario con barra compacta y Recordatorios se identifica al abrir la campana. Xcode conserva el equipo personal de firma. Pendiente de Alex: despliegue autorizado, comprobación visual de Salud y Más, grabación real, teclado y prueba de extremo a extremo con dos cuentas. Una foto que siga fallando tras el despliegue requiere el código del registro Media. Los enlaces públicos de adjuntos históricos requieren migración separada si se desea revocarlos.

## 1 de diciembre · recepción de mensajes y nuevo chat

La pantalla Android descartaba fileKind y partCount, por lo que un archivo iOS se reducía al texto de respaldo. Ahora lee los fragmentos autenticados del servidor y los reproduce desde la caché privada temporal; interpreta también ubicaciones de Apple Maps. En iOS fotos y notas de voz cargan al mostrarse. Los vídeos conservan la carga a petición. Nuevo mensaje abre el chat elegido tras cerrar el selector, también para una conversación preexistente. Se comprobó sintaxis Swift y el diff; pendientes la recepción cruzada en dispositivos y la compilación Android. Partida 5a8607bf.

**Cuidados y paseos.** Las reglas activas del proyecto coincidían con 5a8607bf el 1 de diciembre. Hoy recortaba a tres filas, omitía los adjuntos del resumen y convertía un error de lectura en un historial vacío. Ahora consulta el intervalo completo del día, con el mismo historial que Salud, y muestra fotos y vídeo. El calendario ordena las rutinas por hora y conserva su recurrencia después de completarlas. Hoy, calendario y Salud escriben el check y su registro diario en una transacción con identificador estable por rutina y día. Hoy ofrece acceso a rutina, calendario e historial. Acciones multimedia compactas compartidas y conversaciones recientes en Compartir mascotas. Sintaxis Swift y catálogos comprobados. Probar dos paseos seguidos, un cambio de mascota, y dos cuidadores marcando la misma rutina. Anterior 08850303.

**Galería y publicaciones.** Acceso desde Hoy en Mi perro a la cuadrícula por mascota con carga directa, filtro de foto/vídeo, orden y visor. Las referencias nuevas se paginan de 60 en 60. También se reúnen los medios del Diario y de los últimos 100 cuidados sin copiarlos. El campo mentionUid ya se guardaba: en el detalle no se dibujaba y la carga del enlace en el muro dependía de una vista vacía. Muro y detalle comparten ahora la misma presentación, con acceso al perfil público autorizado y ubicación legible. Pasaron el chequeo de tipos iOS, los 752 textos y cuatro casos de acceso a galería en Firebase projects.test sin despliegue. Antes de probar la galería desplegar firestore:rules en pawly-83dca. Anterior b9020544.

**Mapas y recomendaciones.** El buscador usaba una única consulta de texto de MapKit. La búsqueda de senderismo por ciudad o GPS consulta también el API de Waymarked Trails por un área de unos 15 km de radio; su lista lleva fuente, atribución OSM/ODbL y enlaces a las relaciones originales. Hay caché en memoria de una hora y límite de 25 rutas por búsqueda. Prueba real de una consulta por área de Málaga con límite 18: devolvió 18 rutas, entre ellas Camino Mozárabe desde Málaga y Gran Senda del Guadalhorce. No se presupone que permitan perros. Los lugares de la comunidad tienen mapa de aportaciones publicadas y los profesionales un mapa con resultados reales de Apple Maps. En el mapa general la tarjeta se ancla al pin y toda su información abre el detalle. Más separa categorías y aplica sangría al desplegar, y tiene sección propia para mascotas perdidas. Pasaron el chequeo de tipos de iOS y 757 claves de los siete catálogos. No requiere claves de mapas adicionales. Anterior ba21283a.

**Guardado y actualización de paseos.** Hoy y Salud comparten el guardado y la subida de adjuntos para la mascota seleccionada. Hoy escucha los cambios de Firestore del día y combina el histórico privado y compartido. La galería pagina en el sentido elegido. Verificación de tipos con el SDK local. Pendiente la prueba real con dos paseos desde iPhone.

**Prueba de Alex del 1 de diciembre.** Hoy agrupa los tres accesos a cuidados en una fila. Agenda reúne selector de mes, recordatorios y alta de rutina en el calendario, con leyenda de cinco categorías en una línea y fila de detalle de ancho completo. Diario abre directamente sus controles, conserva en recuerdos nuevos el orden entre capturas y selecciones y mantiene una página por adjunto en el visor. Los recuerdos antiguos conservan el orden disponible (fotos y luego vídeos). Las conversaciones muestran miniaturas de 140 × 100, incluido el fotograma local del vídeo privado, que abre el reproductor. La alerta de mascota perdida está en Personas y mascotas. Paseos y escucha del historial se guardaron en 72a571da. Pasaron el chequeo de tipos Swift, git diff --check y los siete catálogos (757 claves). Validación pendiente en iPhone: dos paseos seguidos con adjuntos, cuatro medios alternos en Diario, permiso de dos cuentas para mensajería y gesto de desplazamiento de Agenda. Para nuevas altas de galería, desplegar solo las reglas de Firestore de esta fase.

**Retomas tras la prueba en Xcode.** Diario oculta la barra vacía mientras se consulta y abre el editor solo por acción del usuario o preferencia guardada. Explorar dedica la cabecera a los controles de navegación. Más separa sus grupos y quita el separador entre copias y mascota perdida.

**Historial y mensajes.** El historial separaba el vídeo de la colección de fotos. Ahora ambos abren el visor compartido de Diario. En Mensajes el área rectangular de la fila abre la conversación. El archivo temporal protegido vive mientras existe el componente, también al presentar su visor. Las conversaciones nuevas indican foto o vídeo en la vista previa cuando no hay texto. Verificadas sintaxis y diferencias. Pendiente envío real entre cuentas.

**Paseos, calendario y galería.** El formulario devuelve la fila confirmada por Firestore con su identificador real. Hoy la incorpora inmediatamente para la mascota correcta, evita repetirla y sigue reconciliando con el listener. La fecha se actualiza al volver del segundo plano y hay reintento tras un error. El acceso desde Hoy abre un calendario específico de rutinas y medicaciones que carga únicamente la programación. Galería tiene una pestaña propia en Mi perro y reutiliza las referencias multimedia existentes. Comprobar varios paseos consecutivos, marcar una rutina y abrir la galería desde la pestaña en el iPhone.

**4 de diciembre · Cuidados.** Cada hora crea una rutina existente en un único lote. La fecha inicial ancla las recurrencias. El calendario observa las rutinas y los registros identificados por rutina y día, permite corregir fechas pasadas sin sobrescribir un check posterior, distingue estados y muestra los siguientes siete días. Hoy comparte el cálculo de vencimientos. Verificados inicio, meses cortos, tres meses y días semanales en Swift. Desplegar firestore:rules antes de crear rutinas con fecha inicial. Los registros previos sin ancla mensual usan la última fecha conocida, y sin fecha quedan para revisar hoy.

**Notas de voz.** La burbuja muestra reproducción, pausa, tiempo transcurrido, duración y control deslizante. Empezar otra nota o grabar interrumpe la anterior. Se conserva la carga autenticada de fragmentos y el archivo temporal protegido. Probar dos cuentas, reapertura, auriculares e interrupción en iPhone.

**Música.** El compositor consulta el Search API oficial de Apple por país. Guarda título, artista y enlace de la canción en el texto compatible del post, incluso junto al mapa. La tarjeta da acceso a la página oficial y permite desplegar el reproductor de Apple con portada y reproducción según el catálogo, sin copiar audio. Android reconoce el enlace en muro y perfil. Comprobados el resultado real de una consulta en España y la página del reproductor. No requiere claves de Apple ni Spotify. Catálogos: 767 claves.

**Compatibilidad y comprobaciones.** Hoy muestra también el estado por toma y actualiza vencimientos mientras está abierto. Al editar una rutina en Android se conserva su fecha inicial. La lista vacía de días de Android es compatible con frecuencias no semanales. Tres evaluaciones de Firebase projects.test superadas (alta privada autorizada, fecha con formato incorrecto y usuario ajeno); no se desplegó. Pasaron el chequeo de tipos iOS de los tres bloques, la sintaxis de los últimos ajustes y las 768 claves en siete idiomas. En iPhone: dos tomas el mismo día, cambios de día y dos cuidadores, voz al reabrir el chat y canción más ubicación en el mismo post.

**Notas de voz · contraste.** En el chat se aplicaba el tinte de la app a los controles sobre la propia burbuja de acento. El audio tiene ahora superficie y tinta adaptativas, Play/Pausa con contraste explícito y un objetivo mínimo de 44 puntos. La barra anuncia los tiempos a VoiceOver y pasa debajo del botón con letra de accesibilidad. Comprobar envío, recepción, carga y pausa en iPhone con ambos modos de apariencia.

**Observaciones de revisión.** Se sacaron del índice 8.068 archivos de dependencias de las pruebas de Firestore. Se conserva el lockfile y se verificó npm ci en modo dry-run sin red. La checklist usa el identificador real. El delegado de Core Location explicita el contrato de ejecución del gestor creado en el actor principal. Pasó el chequeo de tipos con el SDK local, incluido el reproductor, y no reapareció el aviso del delegado.

## 9 de diciembre · Fase 0 de publicación

Rama codex/ios-publicable-2026-12 desde 95fed797. Se reprodujo el fallo de Agenda con la extracción de cadenas de Swift y el comprobador de catálogos: la rama vacía del título condicional generaba la clave vacía. La reproducción corregida solo emite la clave del título visible. Se alinearon las guías con com.alexvilarrubla.pawly. El delegado de localización de la base pasa el chequeo de tipos para iOS tratando avisos como errores.

Los mensajes de búsqueda usan claves de catálogo en siete idiomas. CI ejecuta SwiftLint en el código de la app y SwiftFormat en las vistas recientes de calendario, cuidados, música y voz y en el proveedor de ubicación. Localmente pasaron los contratos Swift, 768 claves en siete idiomas, las 51 pruebas del Worker y los 34 casos de reglas en el emulador de Firestore. Para reproducir el control de estilo, con SwiftFormat 0.64.7 y SwiftLint 0.65.1 ejecutar bash ios/Tests/check-swift-style.sh desde la raíz.

**Regresiones detectadas al ejecutar las pruebas UI de la fase 0.** Agenda volvía inaccesible el selector de mascota. Ahora lo aloja en su barra existente. La prueba del mapa abre el grupo Personas y mascotas antes de seleccionar el aviso. En un simulador local limpio con Firebase Auth y Firestore de demostración pasaron las tres pruebas de integración y las tres de interfaz, incluidas las dos que reprodujeron el fallo. La extracción completa con Xcode local cubrió 542 claves.

**10 de diciembre · Seguimiento de CI.** En 4fa97948 pasaron las reglas, el Worker, la compilación, cinco de seis pruebas de iOS y la navegación del mapa. El runner perdió el proceso de la app al abrir Agenda. Agenda ahora obtiene las rutinas solo por su listener y comprueba la cancelación entre las demás lecturas. El ensayo local tras el ajuste pasó las seis pruebas. GitHub conserva los informes de crash del simulador durante tres días si falla el paso de iPhone.

**Agenda en el simulador de CI.** El informe de 985e6a11 registra un SIGTRAP de UIKit con 101 llamadas de actualización de las celdas visibles de UICollectionView en la pila. La cuadrícula mensual y el detalle del día ahora comparten un ScrollView sin celdas de List autoajustables. La prueba UI también recorre el mes siguiente y el anterior antes de cambiar de mascota e idioma. Las seis pruebas de iOS pasaron en un simulador local limpio.

## Fase 1 · Borrado confirmado de cuenta

El cliente iOS solicita un trabajo con identidad reciente. El cron del Worker inhabilita Auth, espera la caducidad de tokens y elimina por páginas medios (también sin índice), documentos, subcolecciones y la identidad. Los fallos conservan el paso para reintento. Los mensajes de los demás participantes se conservan. Las solicitudes históricas de revisión, incluidas las de Android, siguen su circuito original. Pruebas locales de alcance, paginación, permisos y recuperación superadas. Pendiente el despliegue y el ensayo con una cuenta descartable en staging.

**Acceso con Apple.** Release usa el botón oficial, un nonce aleatorio y la credencial de Firebase. El nombre de usuario automático no revela el correo privado. Para borrar una cuenta vinculada se vuelve a autenticar a su titular y se revoca el código de Apple. Debug mantiene la firma Personal Team. El chequeo de tipos del SDK pasó para acceso, alta de perfil y revocación. Credenciales del proveedor y prueba real pendientes de Alex.

**Privacidad y condiciones.** Manifiesto propio, verificación de los manifiestos empaquetados y páginas públicas en /privacy y /terms del Worker. Acceso desde Ajustes y desde la pantalla de autenticación. La ficha de privacidad se contrasta con el informe del archivo Release en App Store Connect. Falta confirmar el domicilio de contacto antes de publicar.

**Moderación.** Cola de casos abiertos por antigüedad, decisión final atribuida y acciones de Firestore en un lote. Se conserva el formato de cierre de Android. Verificados el chequeo de tipos iOS y la prueba de reglas de permisos, atribución e inmutabilidad. Procedimiento de revisión y contacto público en docs/IOS_MODERATION.md.

**Medios firmados.** iOS y Android envían los bytes al Worker con un token Firebase. El servidor valida carpeta, tipo y tamaño real, firma los parámetros y fija el propietario. Quedan los índices y formatos de lectura existentes. Pasaron 59 pruebas del Worker, los contratos Swift y la validación del paquete de Wrangler en modo dry-run. Los pasos de Apple, despliegue de reglas/índices, secretos, pruebas con dos cuentas y retirada de los presets unsigned figuran en docs/IOS_FASE1_PUBLICACION.md.

El ensayo del ciclo completo eliminó la identidad en Auth emulado y los documentos en Firestore emulado, incluso con un documento padre ausente. Conservó el post y el mensaje ajenos. El proveedor de medios fue simulado. La compilación Kotlin del cliente Android pasó tras corregir imports de Compose y evaluar los textos localizados en contexto de composición.

La prueba iOS de índices multimedia todavía proporcionaba un destino sin esquema y esperaba un formulario unsigned. Se actualizó el transporte de prueba para comprobar HTTPS, autorización, ruta, tipo y bytes enviados al Worker, conservando las verificaciones contra Firestore de ambos índices y propietarios.

## Fase 2 · Preparación de producción

Configuraciones independientes de desarrollo y producción para los clientes y el Worker. Debug usa un ID de aplicación distinto para aislar las cachés. App Check protege las llamadas a Firebase y al Worker (App Attest en iOS Release y Play Integrity en Android Release). Se conservan el acceso con Apple y la revocación. Las cuotas del Worker usan el UID autenticado. Pasaron 63 pruebas del Worker, compilación Kotlin Debug/Release y empaquetado local de ambos entornos de Wrangler. Sin despliegues.

## Bloque A · Backend y operación

**Borrado por lotes.** La prueba original con 1.024 documentos adicionales seguía pendiente tras 201 llamadas al procesador y solo un trabajo avanzaba en la primera llamada. Con el cambio, dos cuentas de demostración terminan a los 132 minutos de cron simulados (133 invocaciones desde el minuto cero), incluidos 65 minutos de espera. Se midieron hasta 41 escrituras por commit y 44 subpeticiones por tick, más el posible intercambio OAuth. El resultado depende del tamaño y la estructura de los datos, de la cola y de los reintentos. La prueba usa Auth y Firestore emulados y Cloudinary simulado. Cuenta y privacidad muestra el estado y la estimación en los siete idiomas.

**App Check.** Comprobadas las once rutas POST contra los transportes Swift y Kotlin. Cada cliente utiliza diez. El Worker devuelve 503 ante configuración obligatoria vacía, registra el motivo y distingue las acreditaciones verificadas para la transición de producción. Pasaron 64 pruebas del Worker y el contrato estático de rutas. La emisión real de tokens requiere los registros de Firebase y dispositivos.

**Operación y copias.** Exportación consistente de Firestore en disco privado, restauración verificada a un destino distinto y programación local de copias y alertas al 80 % de la cuota gratuita. Pasaron dos pruebas de restauración con Firestore emulado y tres pruebas de métricas y programación. La instalación de los LaunchAgents y las pruebas con IAM de staging corresponden al titular. Pasos en docs/IOS_FASE2_OPERACIONES.md.

**Relé multimedia.** Pruebas en local del límite de 40 MiB con y sin longitud declarada, exceso de un byte, ausencia de tipo o firma válida, corte, reintento y recibos incorrectos. Pasaron 68 pruebas del Worker y el contrato de rutas móviles. Los tiempos de red y CPU del plan Free y el almacenamiento real en Cloudinary requieren un vídeo de pruebas en staging.

**Contacto público.** Una sola variable SUPPORT_EMAIL por Worker alimenta soporte, privacidad y términos. Ambos clientes abren el contacto de su entorno. Wrangler local respondió 200 en /privacy, /terms.html y /support con un buzón ficticio. Pasaron 71 pruebas del Worker, la comprobación de las once rutas y las dos compilaciones Kotlin. Falta introducir el buzón real por entorno y comprobar recepción del correo.

## Bloque B · Accesibilidad

**Hoy.** Filas adaptadas a tamaños de accesibilidad, progreso escalable, estado y acción de los cuidados, colores de texto y relleno para modos claro y oscuro y respeto de Reducir movimiento. Prueba UI y captura en AX5 con datos ficticios.

**Agenda.** Cabecera y días que se redistribuyen a texto grande. Los controles de cuidados, recordatorios y gastos identifican la actuación. La prueba AX5 navega entre meses y captura el calendario.

**Mi perro.** Selector con nombre y valor separados, navegación por menú en AX y acciones de Salud y dosis contextualizadas. La prueba cambia la mascota con texto grande y abre Salud.

**Comunidad.** La cabecera y el compositor conservan sus acciones en AX5. El lector anuncia el nuevo mensaje, las acciones del perfil, la posición de cada adjunto y la función del control de voz. El chat evita mover la lectura de VoiceOver cuando llegan mensajes. Prueba UI y captura de Comunidad.

**Explorar.** La selección de sección, los favoritos, las colecciones y los marcadores tienen nombres y estados accesibles. Cerca desplaza el formulario y los resultados en conjunto. El mapa ofrece los mismos puntos mediante una lista para VoiceOver y texto grande.

**Ajustes.** Los colores de tema muestran su nombre y estado seleccionado. A texto grande se redistribuyen en dos columnas. Prueba UI en modo oscuro y prueba de contraste mínimo de 4,5:1 para las cuatro paletas en claro y oscuro.

**Verificación local de B.** Pasaron las nueve pruebas de interfaz y las cuatro de integración en iPhone SE de tercera generación con Auth y Firestore de demostración. La prueba de Ajustes comprueba también el brillo de la pantalla para detectar si el formulario modal sigue claro tras activar el modo oscuro. Capturas AX5 en `docs/accesibilidad/`. Queda la comprobación física de la lectura de VoiceOver.

**B · Explorar en AX5.** En el CI de `7a13f54d`, XCTest intentaba desplazar el menú fijo como parte de la lista. Se amplió el área interactiva y se separó del borde. La prueba verifica etiqueta, visibilidad, interacción, selección de búsqueda y acceso al mapa. Pasó `testLargeTypeExplore` en iPhone SE local.

**B · Explorar en tamaño máximo.** La ejecución remota `49002374627` seguía sin poder pulsar el menú de `049406c3`. Se sustituyó por secciones desplazables con acceso directo y mapa fijo. En iPhone SE pasó la prueba de selección de Cerca, búsqueda y apertura del mapa. La [captura de Explorar](docs/accesibilidad/Explorar.png) se incluye en la exportación del CI.

## Bloque C · Estructura y pruebas

**Música.** La búsqueda utiliza un servicio compartido con caché por país, caducidad, agrupación de peticiones idénticas y límite de frecuencia. Pasaron con transporte simulado las pruebas de caché, URL, deduplicación, errores y respuesta 429. Se verificó el formato de publicación con la implementación anterior y con la extraída.

**Pantallas.** Se separaron las pantallas de `PawlyFeatureViews.swift` y `PawlyParityViews.swift` bajo `ios/Pawly/Screens`. Las 30 pruebas independientes de presentación pasaron antes y después en un iPhone SE. También pasaron las cuatro pruebas de integración, el control de estilo y el catálogo de siete idiomas.

**Stores.** Se separaron modelos de dominio, acceso a Firestore y estado observable tanto para mascotas como para comunidad. Las 34 pruebas de integración y presentación volvieron a pasar tras el traslado.

**Recurrencia iOS/Android.** Los dos clientes usan los mismos nueve casos de calendario. Una rutina diaria creada como `Diario` en Android solo aparecía en la fecha actual en el calendario iOS. Se reprodujo el fallo y se corrigió la lectura de ese valor. Pasaron el contrato Swift y `SharedCareScheduleTest` con Gradle.

**Cobertura.** xccov midió 8.150 de 30.084 líneas ejecutables de Pawly.app (27,09 %) en la ejecución de integración y presentación. CI exige un mínimo inicial del 25 % y rechaza informes sin el binario de la app.

**Flujos de interfaz.** Pasaron alta de mascota, guardar recordatorio, publicación con foto, envío de chat, exportación y restauración y encolado de borrado. Se corrigió el usuario de prueba incompleto que impedía guardar la primera mascota. Solo en simulador Debug y con el proyecto demo se inyectan imagen, transporte de subida y archivo de restauración. Se verificó también la lectura de historial mixto y diario en el emulador.

## Bloque D · Producto

**Historial y Diario.** Cursores de Firestore en ambas listas. El historial conserva las fuentes privadas y compartidas del propietario y el orden por fecha e identificador. Pasó la prueba de cuatro páginas de dos elementos con fechas y posiciones repetidas, un ID duplicado y final de lista impar. Diario carga las páginas restantes al buscar, filtrar u ordenar por más antiguos para consultar las fechas guardadas en el formato de Android.

**Primer uso y listas.** Hoy ofrece crear la primera mascota al terminar la carga. La prueba de alta pasó desde el nuevo acceso. La cámara, la ubicación, el micrófono y los avisos se solicitan al usar cada función. Se añadieron avisos de desconexión y estados de carga, error y vacío en las listas de salud, agenda, gastos, invitaciones, bloqueos, favoritos, colecciones y avisos. Nuevos textos en siete idiomas.

**Comunidad.** El muro conserva las 50 publicaciones en tiempo real y continúa desde ese cursor para consultar las anteriores. Solo aparece «Cargar más» cuando existe otra página. Se mantienen los bloqueos en ambas direcciones y se permite reintentar una consulta fallida.

**Imágenes.** Se piden miniaturas de Cloudinary según su uso en muro, galería, conversación y cabecera de mascota. El visor usa el original. Pasaron los contratos de URL y la prueba de publicación con foto en el simulador. La entrega de imágenes por el proveedor requiere staging.

**Bloque C · Estilo.** Se ampliaron las reglas de SwiftLint a la aplicación y las tres carpetas de pruebas. Se corrigieron los paréntesis redundantes y una enumeración innecesaria. Pasó SwiftLint estricto.

**C y D · Verificación final local.** Pasaron 35 pruebas de integración y presentación tras aplicar SwiftFormat. xccov registró el 30,19 % en esa ejecución. Pasó además la prueba individual con 92 publicaciones y un autor bloqueado en el límite de la primera página. Los 114 archivos Swift pasaron estilo. Los nueve contratos Swift, las traducciones y las rutas de App Check pasaron en local. Swift 6 estricto sigue condicionado al CI.

## Bloque E · Validación y publicación

[Guía de pruebas y ficha](docs/IOS_PRUEBA_Y_FICHA.md) con matriz de dos cuentas, TestFlight, pasos para Crashlytics, metadatos de tienda, siete descripciones, privacidad, capturas y App Check. Se contrastaron los 14 tipos del manifiesto. Quedan la validación física y la configuración externa del titular. Alex confirmó que se mantiene iPad con dos columnas. El euskera se incluye para la app y la web porque la tienda no ofrece esa localización independiente.

**Diario compartido.** Android usa posición 0 en las altas. Para diarios fechados la paginación utiliza `updatedAt` y para contenido heredado sin esa marca utiliza `position`. Se probó la primera página y la continuación de una mezcla de registros de iOS y Android, además del caso sin fechas.

**D · iPad.** Alex eligió mantener las dos familias. La navegación usa dos columnas con barra lateral en ventanas regulares de iPad y conserva las cuatro pestañas en iPhone y en ventanas compactas. Ambas comparten la selección, la mascota y el enrutamiento de avisos. Pasó `testMainNavigationAdaptsToDevice` en iPad Pro de 13 pulgadas con Firebase local, incluida la separación de columnas, el cambio por las cuatro secciones y la vuelta a Hoy.

**D · Avisos de Hoy.** Al revisar la [captura de iPad](docs/accesibilidad/Hoy-iPad.png) se corrigió la repetición de un mismo aviso en varias consultas. El reintento reinicia las lecturas sin reenviar escrituras. La prueba de navegación confirmó un único aviso y el acceso al reintento con una cuenta sin verificar en iPhone SE y iPad Pro. Pasaron SwiftLint y SwiftFormat en 114 archivos y la validación de 787 claves en siete idiomas.

**CI de la rama conjunta.** La ejecución `49024100938` se detuvo en la sangría del editor de perfil. Se reprodujo localmente sin caché, se simplificó el formato de la condición y el script de estilo ahora ignora la caché de SwiftFormat. Pasaron los 114 archivos con las versiones fijadas en CI y el análisis sintáctico del editor.

**Distribución.** Tras pasar [iOS](https://github.com/avilmar625/Pawly/actions/runs/49024408982) y [Firestore](https://github.com/avilmar625/Pawly/actions/runs/49024408997) en `71f3a242`, se detectó que el paquete anterior no incluía la versión ni el número de compilación. Se configuraron 1.0.0 (1) en XcodeGen, las cuatro orientaciones de iPad y la validación del plist generado en CI. La comprobación falló con los metadatos anteriores y pasó en una copia de prueba con los nuevos. Xcode confirmó los valores en los ajustes de Release. Antes de archivar hay que comprobar que el número siga libre en App Store Connect. La firma de distribución y TestFlight siguen pendientes del titular.

## Cierre desde 43a22742

1. **Repositorios.** Los dos stores reciben protocolos y conservan el estado observable. Las lecturas, transacciones y escuchas de Firestore se ejecutan en repositorios independientes. Las seis pruebas con dobles comprueban selección, fallos, altas y bajas, privacidad en ambas direcciones, eventos tardíos y recibos de lectura. Pasaron también tres pruebas contra Firebase local y dos flujos de interfaz (alta y chat).

2. **Cobertura.** Se exige el 45 % en el flujo de iOS. Con informes de prueba, el 44,99 % falla y el 45,00 % y 49,79 % pasan.

3. **Barra flotante.** Antes de corregirlo, la superficie de Hoy llegaba a 667 puntos con la barra desde 584. El margen conserva el área segura nativa en tamaños de accesibilidad. La prueba en SE comprueba los límites de la superficie y el botón, desplaza la lista y abre el calendario. [Captura AX5](docs/accesibilidad/Hoy-Barra.png).

4. **Verificación.** Hoy ofrece reenviar el correo a través de Firebase Auth, evita dobles envíos durante un minuto y vuelve a comprobar al regresar a primer plano. La actualización fuerza la renovación del token antes de volver a escuchar datos. Se mantiene Reintentar para errores de lectura. Pasaron el reenvío en el emulador, la navegación y Hoy en AX5. Queda comprobar la entrega al buzón real.

5. **iPad.** [Hoy](docs/accesibilidad/Hoy-iPad.png) muestra la rutina seleccionada y su control de realización. [Agenda](docs/accesibilidad/Agenda-iPad.png) muestra el día elegido junto al calendario. Desde 680 puntos disponibles se usan dos paneles con desplazamiento independiente. Las ventanas estrechas y los tamaños de accesibilidad usan una columna. Pasó la selección de rutina y día en iPad Pro de 13 pulgadas con propietario y mascota vinculados en Firebase local. En iPhone SE pasaron Agenda en AX5, el desplazamiento sobre la barra y el reenvío del correo.

## Cierre B desde 8634f325

1. **CI.** El job de iOS anterior tardó 36 min 56 s en [8634f325](https://github.com/avilmar625/Pawly/actions/runs/49091134526). Se solapan el arranque, la validación estática, la compilación instrumentada y las suites. Al cambiar iOS o abrir una PR hacia main se ejecuta la interfaz completa en dos grupos. En los demás pushes se ejecuta una selección de humo. `build-ios` exige todos los resultados y la cobertura real combinada del 45 %. Validación local con actionlint, exportación y fusión de dos copias del mismo informe sin duplicar líneas, estilo, contratos, localizaciones, 71 pruebas de Worker y 36 de reglas. Pendiente medir el flujo nuevo en GitHub.

2. **Concurrencia.** Activado el control completo con Swift 5. La generación de SIL del módulo con el compilador 6.4.2 pasó en los modos 5 y 6. Los 63 avisos iniciales se redujeron a dos de API de FCM, detallados en [el inventario](ios/SWIFT6_PENDIENTES.md). Pasaron estilo, contratos y traducciones. La activación de Swift 6 depende del CI de la rama.

3. **Distribución.** Solo el proyecto opcional PawlyDistribution incluye Distribution, con opciones independientes para APNs, modo de notificaciones remotas y Crashlytics con símbolos del archivo firmado. Debug y Release conservan sus perfiles y dependencias habituales. Pasaron tres combinaciones en carpetas temporales, las verificaciones negativas del proyecto habitual y actionlint. No se firmó, activó ni subió nada. [Lista para el titular](docs/IOS_APNS_CRASHLYTICS.md).

4. **Repositorios por dominio.** Seis contratos independientes para cuidados, rutinas, pasaporte, diario, galería e invitaciones. Comunidad se separa por publicaciones, alertas, interacciones, perfiles y chat. Se compararon las implementaciones con las de los archivos originales. Pasaron el análisis del módulo en Swift 6, los contratos, el estilo y las traducciones.

5. **Pruebas de comportamiento.** Ocho casos nuevos cubren recordatorios, cambios de sesión, rechazo de escrituras, copia, restauración, tipos de Firestore y paginación con empates y registros inválidos. Pasaron 16 pruebas seleccionadas, incluidas las integraciones con Firebase local, contratos, localizaciones y estilo. Se mantiene el mínimo del 45 % hasta disponer de una cobertura completa superior al 55 % con margen.

6. **iPad.** Se mantiene la selección de rutinas de Hoy. Salud, Diario y Galería muestran la selección en el panel derecho. Agenda incluye los datos de las actuaciones y la fecha actual al regresar al mes en curso. Pasó el recorrido de las cinco secciones en iPad Pro de 13 pulgadas con Firebase local, incluida la selección de una miniatura mientras carga y la comprobación de la fecha de hoy. Se actualizaron las capturas de [Salud](docs/accesibilidad/Salud-iPad.png), [Diario](docs/accesibilidad/Diario-iPad.png) y [Agenda](docs/accesibilidad/Agenda-iPad.png).

7. **Capturas.** [Generador](docs/IOS_APP_STORE_CAPTURAS.md) local y optativo con siete idiomas, cuatro pantallas y dos tamaños. Español e inglés por defecto. El exportador rechaza dimensiones incorrectas, capturas duplicadas y ausencias. Los tests no añaden tiempo a la ejecución normal del CI.

**Medición adicional.** Los jobs interrumpidos de `3a39747b` dedicaron entre 162 y 235 s a Homebrew. Se sustituyó por el binario oficial de XcodeGen 2.48.0 con SHA-256 verificado. La descarga local duró 1,16 s. El resumen de Actions incluye el tiempo transcurrido desde la selección de suites y los aciertos de caché. Los runs cancelados no sirven como medición de extremo a extremo.

**Revisión de capturas.** Se encontraron contadores en castellano en las capturas inglesas. Se han corregido las claves de interpolación de Hoy y de los encabezados de sección en los siete idiomas y se verifica el contador inglés en la prueba de capturas. Pasaron 806 claves, estilo, contratos y la comprobación de concurrencia del módulo.

**Encabezados localizados.** La comprobación de títulos reprodujo tres ausencias en las secciones de Salud y alertas. Se han traducido y se localiza el tipo del próximo cuidado en Hoy sin alterar los valores de Firestore. Pasaron 809 claves en siete idiomas, 461 textos directos, 69 opciones, contratos, estilo y la comprobación del módulo en Swift 6.

### Ronda de cierre desde 6a09d40b · codex/ios-cierre-2026-12-c

**Traducciones.** [Copias para revisión](docs/traducciones/README.md) con 809 claves por idioma y 30 términos contextualizados. Se compararon las 5.663 filas con los catálogos mediante plutil. Para regenerarlas, ejecutar `python3 ios/Tests/export-localizations.py`. Falta la revisión lingüística humana.

**Eliminación de cuenta.** `/delete-account` explica las solicitudes por correo, Android e iOS y la conservación de datos. Utiliza el contacto validado del entorno. Se reprodujo el 404 y pasaron 73 pruebas del Worker, TypeScript, la comprobación de rutas y las diez peticiones GET y HEAD de Wrangler local. No se ha desplegado. Tras probar el buzón y el dominio real, completar el enlace en Play Console.

**Capturas de iPad.** La barra del sistema se oculta en el simulador durante las capturas de demostración. La opción no está en dispositivos ni en Release. Pasaron los siete recorridos XCUITest y se verificó la ausencia de fecha en las 28 imágenes de 2064 × 2752, con una imagen antigua como control. El ZIP local incluye las 28 capturas de iPhone ya validadas. [Regeneración](docs/IOS_APP_STORE_CAPTURAS.md).

**Dependabot y secretos.** Validado el esquema de [Dependabot](.github/dependabot.yml) para GitHub Actions, Gradle y los dos proyectos npm. Agrupación semanal de parches y versiones menores por ecosistema. Las actualizaciones de versión se activarán al integrar los manifiestos y este archivo en la rama predeterminada `main`. SwiftPM se declara en XcodeGen, sin Package.swift versionado. Hay que revisar Firebase y GoogleSignIn por separado. La API del repositorio confirmó Secret scanning y Push protection activos. En Settings → Advanced Security faltan Dependabot alerts y Dependabot security updates. Comprobar también Dependency graph.

**Transacciones.** La prueba de chat con Swift 6 reprodujo una infracción de aislamiento al sincronizar perfiles. Se han sustituido las dos transacciones directas por el adaptador Sendable. Pasaron las dos pruebas nuevas de transacciones, el alta de mascota y el chat con Swift 6 en una copia temporal. La rama sigue en Swift 5 estricto hasta el verde del CI.

**CI y cobertura.** `6a09d40b` tardó 33 min 06 s. La unión de Xcode informó de un 38,25 % y falló, aunque todas las suites pasaron. En `6d0b4246` fueron 26 min 24 s y 38,28 %. El nuevo cálculo exige las mismas funciones y el mismo total en todas las suites. Cuenta el máximo observado por función sin sumar ramas solapadas. Con los artefactos originales se reprodujo el fallo y se verificó un mínimo de 49,54 % y 49,56 % respectivamente. Se conserva el umbral del 45 %.

### Prueba en iPhone · codex/ios-probar-en-iphone

**Emuladores.** El esquema compartido Pawly Emuladores activa los servicios locales solo al ejecutar en Debug del simulador. Pasó la compilación, se comprobó el XML de Run y se pudieron consultar Auth y Firestore con `tools/emulators/start.sh`. El esquema Pawly sigue separado.

**Configuración.** En Debug la pantalla indica FirebaseDevelopment.plist y las claves de staging. Para Release identifica GoogleService-Info.plist. Los diagnósticos no muestran valores. Pasaron los contratos Swift de ambos entornos y las comprobaciones de estilo y traducción.

**Diagnóstico.** Siete pruebas de ejemplo y ejecución real de `tools/staging/doctor.py`. Se verifican el plist, el proyecto, las reglas desplegadas, la configuración de App Check y la salud del Worker. `python3 -B tools/staging/sync.py` descarga el archivo y actualiza los ajustes ignorados por Git. En Debug se admite correo sin cliente OAuth si el proyecto aún no tiene Google. Release sigue exigiendo el cliente correcto.

**Staging.** Proyecto Firebase independiente sin facturación, apps .dev, Firestore en Madrid, reglas e índices desplegados. Worker de staging en monitor con identidad independiente, /health y /delete-account verificados. El esquema Pawly activa -FIRDebugEnabled solo al ejecutar Debug. Pasaron 73 pruebas del Worker. Se generó la variante de distribución opcional con APNs y Crashlytics y se compiló para simulador arm64 sin firma ni envío.

**Acceso verificado.** Authentication de staging tiene activos correo con contraseña y Google. Se ha vuelto a descargar el plist, regenerado el proyecto y compilado Debug. Se han verificado el identificador .dev, los esquemas de retorno de Google, el proyecto, la URL de staging y la ausencia del plist de producción. Las pruebas del diagnóstico se ejecutan sin red en el CI. Falta un entorno independiente de Cloudinary para las subidas y el borrado completo.

**Guía.** [Prueba en iPhone](docs/IOS_PROBAR_EN_IPHONE.md) recoge los tres recorridos y lo que debe hacer el titular. Se actualizaron los CSV a 810 claves en siete idiomas. Pendientes firma personal y token en el iPhone real. No se firmó ni se subió ningún binario.

## 13 de diciembre · CI y entorno de pruebas

**Restauración.** En la rama de cierre falló la espera del selector tras relanzar la app. Se consulta en un solo paso el perfil cargado en el árbol de accesibilidad actual. Pasaron localmente copia y restauración, alta de mascota, chat y dos transacciones contra demo-pawly en una copia de la app con Swift 6.

**Cloudinary.** El diagnóstico distingue si falta el nombre local, si falta alguno de los tres secretos en el Worker de staging o si Wrangler no pudo consultarlo. Pasaron las diez pruebas sin red. La comprobación de staging confirma que faltan nombre y secretos. Sin un entorno de pruebas separado quedan pendientes las subidas y el borrado completo. No se conectó con producción ni se contrató ningún servicio.

**Medios sin credenciales.** Pasaron el contrato de iOS en Swift 6, el análisis de TypeScript y las 74 pruebas locales del Worker. Se verifica que el cliente no prepara una petición con el nombre vacío o sin resolver y que, si falta cualquiera de los tres secretos, el Worker devuelve 503 sin transmitir datos a Cloudinary.

**Preparación de Swift 6.** Aisladas las operaciones de las pruebas de interfaz y los datos de chat. Se evitó enviar un usuario de Firebase entre actores y capturar una mascota mutable en inserciones concurrentes. Pasaron 52 pruebas de integración y dos de interfaz (contraseña y copia/restauración) en la compilación local con los tres targets en Swift 6, sin omitir comprobaciones de concurrencia.

**Swift 6 activado.** [CI de referencia de cd62fec3](https://github.com/avilmar625/Pawly/actions/runs/49162986524) en verde, 28 min 41 s. Cobertura de 21.761/43.825 líneas (49,65 %, mínimo 45 %), comprobada también localmente con los informes de las tres suites. Firestore también pasó. Se activó Swift 6 con concurrencia completa en los tres targets, se actualizó el modo de los contratos y SwiftFormat. En las pruebas locales de migración se cubrieron nueve recorridos distintos de interfaz. Pasaron los contratos, las traducciones de siete idiomas y el estilo. Falta el CI de este cambio y la verificación en el iPhone real. Se mantiene aislado el único entorno de Cloudinary del titular, considerado de producción.

## 14 de diciembre · Acceso de pruebas y compilación

**CI.** En f56cafb6 pasó Firestore y falló la compilación Swift 6 de iOS en Xcode 16.4 al cruzar fronteras de aislamiento con JSON y resultados de SDK. El cliente JSON hereda el aislamiento del llamador y los trabajos macOS usan el Xcode predeterminado de macos-26. Pasaron actionlint y la compilación local con Swift 6 en Xcode 27.2. Se conserva la concurrencia estricta y queda pendiente validar la nueva ejecución en GitHub.

**Acceso y recuperación.** La compilación física Debug usa el proyecto de pruebas. Allí están habilitados correo con contraseña y protección contra enumeración. Se ha aclarado la separación de cuentas en Debug, unificado el tratamiento del correo y añadido un diálogo para confirmar o corregir la dirección, con una respuesta privada que no promete la entrega. Actualizados los siete idiomas y la guía de iPhone.

En demo-pawly pasaron registro, acceso con espacios y mayúsculas, solicitud de enlace, cambio de contraseña y nuevo acceso conservando el identificador de cuenta. Pasaron las dos pruebas de interfaz de autenticación y la de copia/restauración. Estilo y catálogo validados. Sin envío de correo real ni operaciones en producción. Falta validar la entrega real de correo y el CI del nuevo commit.

## 14 de diciembre · Salud y multimedia en pruebas

**Salud.** El botón para añadir cuidados abre el formulario directamente. La lista se sigue abriendo desde su enlace de navegación. La prueba en el simulador compacto con demo-pawly guardó un paseo, volvió a Salud y abrió y cerró Compartir. Se eliminó la presentación anidada del historial sin barra de navegación.
