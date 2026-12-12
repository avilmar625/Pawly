# Validación en dispositivos y ficha de Pawly

## Prueba en staging

Usa dos cuentas desechables, A y B, un iPhone y un Android en el mismo proyecto de staging. Para las pruebas de distribución, utiliza los identificadores y la firma de la build que estés validando. El esquema Release actual apunta a producción. Reserva el borrado y las modificaciones de datos de prueba para staging. Anota versión, build, dispositivo, sistema y hora de cada fallo. Usa fotografías ficticias y conserva el identificador de incidencia junto al resultado. Repite cambiando emisor y receptor cuando corresponda.

| Flujo | Qué hacer | Resultado que permite aprobar |
|---|---|---|
| Alta e identidad | Crear A, verificar su correo, cerrar sesión y entrar. En iPhone probar Apple con correo oculto. En Android y en iPhone probar Google. Cancelar un intento y volver a entrar. | Se abre la cuenta correcta, conserva su mascota al reiniciar y permite cerrar sesión. |
| Primera mascota | Desde una instalación limpia, crear Uma, salir y abrir Hoy. Denegar ubicación y micrófono hasta utilizar esas funciones. | Uma persiste. Cuidarla funciona con los permisos denegados. |
| Cuidados compartidos | A invita a B desde iPhone. En Android B acepta. A crea una rutina con dos tomas, marca una y B la desmarca. Registrar dos paseos el mismo día. | Ambos ven las dos tomas y sus estados por separado tras reiniciar. Hoy e Historial muestran los dos paseos. |
| Avisos | Programar un recordatorio local próximo. Bloquear el iPhone. Solo si se incorpora APNs en otra build (la actual no tiene esta capacidad), hacer que B envíe un mensaje con la app de A en segundo plano y después con la app cerrada. | Registrar recepción y hora de cada aviso por separado. Tocar el aviso abre el destino correcto. |
| Mensajes | Enviar una foto, un vídeo, una nota de voz y una ubicación. Cerrar y reabrir el chat. Cerrar sesión e intentar reabrir el chat desde el enlace anterior. | Ambos participantes ven el componente adecuado, el audio permite avanzar y cerrar sesión impide reabrir el contenido. |
| Diario y galería | Añadir una foto y un vídeo al diario. Revisar la galería. Crear un cuidado con ambos medios y abrir el historial. | Se puede deslizar entre los dos medios y volver a la lista sin perder la selección. |
| Comunidad | A publica una foto, B comenta. Bloquear a B, salir y volver a entrar. | Se respetan las restricciones de visibilidad y contacto después del reinicio. |
| Copia | Crear copia en staging, anotar fecha y contenido, eliminar un apunte de prueba, modificar otro y restaurar dos veces. | Se recupera el apunte perdido, se conserva la modificación posterior y la repetición no duplica datos. |
| Accesibilidad | Activar VoiceOver, tamaño máximo y Reducir movimiento. Recorrer Hoy, Agenda, Mi perro, Comunidad, Explorar y Ajustes. Alternar claro y oscuro. | El foco sigue el orden de lectura, se anuncian nombre, acción y estado, y cada control sigue al alcance. |
| iPad | En una ventana amplia, recorrer las cuatro secciones de la barra lateral, abrir Ajustes y volver. Reducir el ancho hasta ver las pestañas y ampliarlo de nuevo. Abrir un aviso de chat. | El contenido cambia en la segunda columna. Al cambiar de ancho se conserva la sección y la mascota. El aviso selecciona Comunidad y abre el chat. |
| Eliminación | Al final, solicitar el borrado de A y anotar hora y estado. En staging revisar el trabajo hasta su finalización. Intentar iniciar sesión y abrir desde B un recurso privado que pertenecía a A. | A pierde el acceso, el trabajo termina tras la ventana de espera y los recursos eliminados dejan de estar disponibles. Se conserva la cuenta B. |

## Abrir la versión revisada en Xcode

Actualiza el checkout de iOS a la rama `codex/ios-publicable-2026-12-c` cuando esté publicada. Desde la raíz ejecuta estos comandos para incluir las pantallas nuevas en el proyecto generado.

```sh
cd ios
xcodegen generate
open Pawly.xcodeproj
```

Para una prueba de desarrollo selecciona el esquema Pawly, Debug y el dispositivo físico. Usa la configuración de staging descrita en la [guía de entornos](IOS_FASE2_OPERACIONES.md). Mantén desactivados los argumentos del emulador local en el dispositivo.

## TestFlight y fallos

1. En `ios/project.yml`, dentro de `targets.Pawly.settings.base`, comprueba `MARKETING_VERSION` y `CURRENT_PROJECT_VERSION`. Los valores iniciales son `1.0.0` y `1`. Usa la versión de la ficha y, para cada nueva subida de esa versión, un número de build superior al último de App Store Connect. Vuelve a ejecutar `xcodegen generate` desde `ios` después de modificarlos. En Xcode elige el equipo de distribución y archiva el esquema Release para dispositivo genérico. En Organizer valida el archivo, comprueba el identificador y distribúyelo a App Store Connect. Conserva el archivo y sus dSYM.
2. En App Store Connect abre Pawly → TestFlight, espera el procesamiento y completa la declaración de cifrado según el binario. Asigna el build al grupo interno, escribe qué probar y ejecuta la matriz. Para un grupo externo, proporciona contacto, acceso de revisión e información beta y envía el build a Beta App Review cuando se solicite. [Guía de TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
3. El proyecto de iOS usa Firebase y todavía requiere integración explícita para recibir informes en Crashlytics. Si decides habilitarla, incorpora el producto FirebaseCrashlytics al target mediante XcodeGen, configura los dSYM y el script oficial de símbolos en Release, revisa la declaración de diagnósticos y el modo de recogida antes de distribuir. En una build interna dedicada instala la compilación, detén la ejecución desde Xcode, ábrela desde el dispositivo sin depurador, provoca el fallo de prueba de la guía y vuelve a abrir la app. Confirma la versión y una traza simbolizada en Firebase. Usa Organizer y los informes de TestFlight para el binario actual. [Crashlytics para iOS](https://firebase.google.com/docs/crashlytics/ios/get-started)
4. Para dar por superada la beta, comprueba que la matriz pasa con ambos clientes, los recordatorios locales funcionan en distribución, se ha observado un borrado completo en staging y cada cierre inesperado o incidencia de acceso a datos se ha resuelto y vuelto a probar. Registra el build candidato exacto.

## App Store Connect

En Mis apps crea o abre Pawly con el identificador de distribución. Completa nombre, idioma principal, categoría, clasificación por edades y derechos de contenido. En la versión añade descripción, soporte, URL pública de privacidad y capturas. En información de revisión incluye credenciales de una cuenta de demostración y los pasos para probar cuidados, medios y moderación. Comprueba los enlaces desde una sesión sin autenticar. Adjunta el build validado.

Genera capturas con datos ficticios en un iPhone grande, por ejemplo a **1320 × 2868 px**, y también en un iPad de 13 pulgadas a **2064 × 2752 px**. Captura contenido representativo de esa versión en cada dispositivo. Las cinco capturas AX5 del SE sirven para la revisión de accesibilidad. Apple también acepta otras resoluciones y especifica fechas por familia de dispositivos. [Especificaciones de Apple](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

El manifiesto de Pawly declara 14 tipos de datos vinculados al usuario para funcionalidad de la aplicación, sin seguimiento publicitario. En App Privacy contrasta los tipos de datos del informe generado por Organizer con los flujos habilitados, los SDK y el manifiesto del archivo Release. Usa la tabla del proyecto para declarar datos vinculados, finalidades y recogida opcional. Si añades Crashlytics, revisa identificadores y diagnósticos antes de publicar la nueva build. [Inventario de Pawly](IOS_APP_STORE_PRIVACY.md) · [Privacidad en App Store](https://developer.apple.com/app-store/app-privacy-details/)

### Texto de la ficha

| Idioma | Descripción |
|---|---|
| Español | Organiza los cuidados de tu mascota con Pawly. Consulta sus rutinas, lleva al día el historial y guarda fotos y vídeos de vuestros paseos. Comparte los cuidados con otra persona y conversa con la comunidad. |
| Català | Organitza les cures de la teva mascota amb Pawly. Consulta les rutines, mantén l’historial al dia i desa fotos i vídeos de les vostres passejades. Comparteix les cures amb una altra persona i conversa amb la comunitat. |
| English | Keep track of your pet’s care with Pawly. Check daily routines, update their care history and save photos and videos from your walks. Share care with another person and chat with the community. |
| Français | Organisez les soins de votre animal avec Pawly. Consultez ses routines, tenez son carnet à jour et gardez les photos et vidéos de vos promenades. Partagez les soins avec un proche et échangez avec la communauté. |
| Deutsch | Mit Pawly behältst du die Pflege deines Haustiers im Blick. Plane tägliche Aufgaben, führe ein Pflegetagebuch und sammle Fotos und Videos von euren Spaziergängen. Teile die Betreuung mit anderen und tausche dich mit der Community aus. |
| Português (Portugal) | Organiza os cuidados do teu animal com a Pawly. Consulta as rotinas, mantém o historial atualizado e guarda fotografias e vídeos dos vossos passeios. Partilha os cuidados com outra pessoa e conversa com a comunidade. |
| Euskara | Antolatu zure maskotaren zaintza Pawlyrekin. Kontsultatu eguneroko zereginak, eguneratu zaintza-historia eta gorde ibilaldietako argazkiak eta bideoak. Partekatu zaintza beste pertsona batekin eta hitz egin komunitateko kideekin. |

El euskera está disponible dentro de Pawly. Apple admite español, catalán, inglés, francés, alemán y portugués para los metadatos de la tienda. Reserva el texto en euskera para la página de soporte o promoción de Pawly. [Idiomas de metadatos admitidos](https://developer.apple.com/help/app-store-connect/reference/app-information/app-store-localizations/)

## App Check en Firebase Console y Cloudflare

1. En Firebase abre el proyecto de **staging** → Configuración del proyecto → General → Tus apps. Copia el ID de aplicación Firebase de iOS y el de Android. En App Check registra ambas apps con App Attest para la distribución iOS y Play Integrity para la distribución Android. En las compilaciones de desarrollo utiliza los proveedores de depuración de cada plataforma. Los tokens de depuración son exclusivos del entorno de pruebas.
2. En `backend/cloudflare-worker/wrangler.toml`, sección `[env.staging.vars]`, rellena `APP_CHECK_APP_IDS` con los dos ID separados por coma y revisa el identificador y número del proyecto. Desde `backend/cloudflare-worker`, ejecuta `node check-environment.mjs staging` y revisa el resultado antes del despliegue de pruebas descrito en la guía de operaciones. Prueba ambos clientes contra ese entorno. [Configuración del Worker y criterio monitor → enforce](IOS_FASE2_OPERACIONES.md)
3. En Firebase Console → Seguridad → App Check → APIs, abre **Cloud Firestore** y examina las solicitudes verificadas y sin verificar durante sesiones reales de los dos clientes. Cuando compruebes los clientes de pruebas, pulsa **Enforce** y confirma en staging. Deja hasta 15 minutos para que el ajuste se aplique. Tras la propagación prueba lectura y escritura con ambos clientes y que una llamada sin atestación sea rechazada. Conserva métricas y versión.
4. Repite el inventario de IDs en el proyecto de producción antes de cualquier cambio posterior. Para producción, revisa siete días de métricas y el umbral del 99 % de tráfico verificado según la guía de operaciones. Configura la exigencia de tokens del Worker por entorno y la de Firestore en Firebase Console. Registra por separado cuándo activas cada una y cómo volver a monitorización. [Activar cumplimiento en Firebase](https://firebase.google.com/docs/app-check/enable-enforcement)
