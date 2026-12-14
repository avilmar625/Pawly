# Probar Pawly en iPhone

| Dispositivo | Esquema y acción | Datos |
| --- | --- | --- |
| Simulador sin cuenta de Apple | Pawly Emuladores → Run | Auth y Firestore de demostración en el Mac |
| Tu iPhone con Personal Team | Pawly → Run, Debug | Firebase y Worker de staging, identificador `com.alexvilarrubla.pawly.dev` |
| Otros iPhone con TestFlight | Archivo firmado para distribución, cuando tengas membresía | El esquema de distribución **usa producción**. No lo uses para probar staging. |

## A. Simulador local

1. Desde la raíz, ejecuta `(cd ios && xcodegen generate)` y abre `ios/Pawly.xcodeproj`. Necesitas Xcode, XcodeGen, Node.js 22 recomendado, Firebase CLI y Java 21.
2. En Terminal ejecuta `tools/emulators/start.sh`. Espera a que aparezcan Auth y Firestore. Mantén abierta la terminal. Los puertos locales son 9099 y 8080.
3. En Xcode selecciona **Pawly Emuladores**, un iPhone simulado y pulsa ⌘R. Si Xcode pregunta por un equipo, comprueba que has elegido un simulador.
4. Regístrate con una dirección ficticia de ejemplo. Pide verificarla. Abre en el Mac el enlace local de la terminal y vuelve a entrar en Pawly. No compartas ese enlace.
5. Prueba crear una mascota, registrar un cuidado, cambiar de fecha y editar el diario. Puedes probar las reglas y sincronización local. El correo se simula. No prueba Google, Apple, APNs, App Attest, cargas a Cloudinary ni la entrega de mensajes a dispositivos externos. El script no emula el Worker. Evita las acciones que consultan servicios externos si necesitas aislamiento completo.
6. Detén los emuladores con Control+C. Al reiniciarlos se pierde la base en memoria. Si reaparece una sesión anterior, cierra sesión o reinstala la app del simulador.

## B. Tu iPhone con la cuenta gratuita

### Primera ejecución

1. En tu copia de Pawly selecciona la rama `codex/ios-probar-en-iphone`. Si ya tienes los archivos locales, abre **ios/Pawly.xcodeproj**. Si acabas de clonar o falta la configuración, en la raíz ejecuta los comandos de la sección siguiente. No copies el plist de producción.
2. Conecta el iPhone por cable, desbloquéalo y acepta la confianza en el Mac. Si iOS lo pide, activa Ajustes → Privacidad y seguridad → Modo de desarrollador, reinicia y confirma.
3. En Xcode → Settings → Accounts añade tu Apple ID. En el proyecto azul Pawly → TARGETS → Pawly → Signing & Capabilities → **Debug** elige Automatically manage signing y tu **Personal Team**. Comprueba el sufijo `.dev`. No añadas Push Notifications, Sign in with Apple ni App Attest a Debug.
4. Selecciona **Pawly**, tu iPhone y Product → Scheme → Edit Scheme → Run → Info → **Debug**. En Arguments debe estar marcado `-FIRDebugEnabled` y ausente `-PawlyLocalEmulators`. Pulsa ⌘R. Si aparece «desarrollador no fiable», confía en tu propia cuenta en Ajustes → General → VPN y gestión de dispositivos.
5. Registra el token del dispositivo como se indica más abajo. Crea una **cuenta de prueba** en Pawly, verifica el correo y vuelve a entrar. Las cuentas y mascotas reales no aparecen en staging. Comprueba también Google, crear una mascota, guardar una rutina, cerrar y abrir, y consultar la agenda.
6. Con Personal Team el perfil caduca a los **7 días**. Vuelve a conectar el iPhone, elige el mismo equipo, identificador y esquema y pulsa ⌘R para renovar e instalar. Evita desinstalar antes de sincronizar tus datos. Consulta los [límites de la cuenta gratuita de Apple](https://developer.apple.com/help/account/basics/about-your-developer-account/).

### Si no puedes entrar con tu cuenta anterior

La app Debug usa una base de cuentas y datos de pruebas independiente. En la primera ejecución elige **Continuar con Google** o **Regístrate**. Puedes usar el mismo correo y una contraseña distinta para pruebas. Tu perfil empezará vacío. Vuelve a entrar siempre con el método que hayas usado aquí.

**He olvidado mi contraseña** permite confirmar o corregir el correo. La recuperación de esta versión solo consulta el proyecto de pruebas. Por privacidad, [Firebase no confirma si existe una cuenta](https://docs.cloud.google.com/identity-platform/docs/admin/email-enumeration-protection). Si no recibes el enlace, revisa la carpeta de spam y si entraste con Google, vuelve a usar Google. No cambies el plist de Debug por el de producción.

### Si cambias de Mac, de copia o de configuración

```sh
firebase login
python3 -B tools/staging/sync.py
python3 -B tools/staging/doctor.py
(cd ios && xcodegen generate)
open ios/Pawly.xcodeproj
```

El sincronizador lee exclusivamente el proyecto de pruebas. Guarda `ios/Pawly/FirebaseDevelopment.plist` y `ios/Config.staging.local.xcconfig`, ignorados por Git. Conserva el nombre local de Cloudinary y el equipo que hayas puesto en el xcconfig. El diagnóstico no modifica nada. Si falta únicamente Cloudinary puedes probar el acceso y los datos de Firestore. Las subidas y el borrado completo de medios quedan pendientes. No pruebes el borrado de cuenta en staging hasta configurar Cloudinary, porque el proceso espera la confirmación de eliminación de archivos.

### Registrar App Check en tu propio iPhone

1. En Xcode abre View → Debug Area → Activate Console. Ejecuta Pawly en tu iPhone con ⌘R. Busca **App Check debug token** en la salida de Firebase. Copia únicamente la cadena entre comillas, sin publicarla ni enviarla por chat. Si no aparece, comprueba los argumentos de Run y vuelve a iniciar la app desde Xcode.
2. Abre [App Check de Pawly Staging](https://console.firebase.google.com/project/pawly-staging-avilmar625/appcheck/apps). Confirma que el proyecto es **Pawly Staging** en Spark. En Apps busca la app de iOS terminada en `.dev`. En el menú ⋮ elige **Administrar tokens de depuración** → **Añadir token de depuración**.
3. Pon un nombre que identifique tu dispositivo. Pega el token y guarda. Detén y vuelve a ejecutar desde Xcode. Si se filtra o cambia, revoca el anterior desde ese menú. No lo uses en otro iPhone. Sigue la [guía del proveedor de depuración](https://firebase.google.com/docs/app-check/ios/debug-provider).
4. El Worker de staging comienza en `monitor`. El cliente puede necesitar un token válido antes de llamar al Worker. No habilites la aplicación obligatoria de App Check hasta comprobar iOS y Android. Las versiones distribuidas utilizan App Attest y no llevan tu token de desarrollo.

### Lo que queda en las consolas

1. En [Authentication de staging](https://console.firebase.google.com/project/pawly-staging-avilmar625/authentication/providers) comprueba Correo electrónico/contraseña y Google si falla el inicio. Ambos se habilitaron en esta ronda. No actives Identity Platform ni vincules facturación.
2. Si tienes un entorno **aislado y gratuito** de Cloudinary, selecciona ese entorno, abre Settings → API Keys y revisa el nombre de nube y sus credenciales. Si solo tienes el entorno real o te pide pagar, omite esta parte. No reutilices claves ni medios reales.
3. En [Cloudflare](https://dash.cloudflare.com/) entra en Workers & Pages → **pawly-api-staging** → Settings → Variables and Secrets. Añade como secretos `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY` y `CLOUDINARY_API_SECRET` solo en ese Worker. Guarda y aplica. En el Mac añade solo el nombre público en `CLOUDINARY_CLOUD_NAME` del xcconfig de pruebas. No pongas la clave ni el secreto en la app.
4. Repite el diagnóstico. Verifica [salud del Worker](https://pawly-api-staging.alexvilarrubla619.workers.dev/health) y prueba una imagen ficticia. El diagnóstico comprueba el nombre local y la presencia de los tres secretos en el Worker de pruebas. Usa Wrangler desde `backend/cloudflare-worker` (instala con `npm ci` allí y usa `npx wrangler login` si falta la sesión). No lee claves ni comprueba si son válidas. Confirma la subida y la eliminación solo en el entorno de pruebas.

[Cloudinary Free](https://cloudinary.com/documentation/developer_onboarding_faq_find_credentials) incluye un único entorno. Si se usa en producción, una carpeta de pruebas o una segunda API key no lo aíslan. [Las condiciones de uso](https://cloudinary.com/trust/aup) prohíben abrir cuentas adicionales para eludir los límites. Si aparece una petición de pago, detente.

## C. Otros iPhone mediante TestFlight

Este paso se prepara para más adelante. La prueba local de compilación no crea un archivo válido para distribuir.

1. Necesitas membresía activa del Apple Developer Program, doble factor, acuerdos vigentes, Team ID y acceso a App Store Connect. Crea o comprueba el identificador explícito `com.alexvilarrubla.pawly`, las capacidades de Sign in with Apple y App Attest, el certificado Apple Distribution y el perfil App Store Connect del mismo equipo. Xcode puede gestionar certificado y perfil. Las notificaciones y Crashlytics son opcionales y tienen [instrucciones separadas](IOS_APNS_CRASHLYTICS.md).
2. En App Store Connect → Apps → + → Nueva app selecciona iOS, nombre, idioma, identificador y SKU. Comprueba que tienes permisos para subir compilaciones y gestionar TestFlight. Configura los servicios y la privacidad de la versión que se vaya a distribuir antes de invitar a nadie. El esquema actual enlaza con producción. **Si necesitas una beta aislada de producción, no distribuyas esta variante**. Requiere preparar otra app de distribución con su propio identificador y servicios de pruebas.
3. Solo cuando autorices la publicación, comprueba versión y número de compilación, elige un destino genérico de dispositivo, Product → Archive → Organizer → Validate App → Distribute App → App Store Connect. Resuelve la pregunta de cifrado según el uso real. Espera al procesamiento. No subas una compilación marcada solo para internos si deseas compartirla con externos.
4. En TestFlight → Información de prueba rellena descripción, correo de comentarios, contacto de revisión y acceso a una cuenta ficticia si el equipo de revisión necesita iniciar sesión. No uses cuentas personales. En la compilación, en **Qué probar**, puedes pegar este texto.

> Crea una mascota de prueba y añade dos rutinas. Marca una como completada y desmárcala. Comprueba la agenda de hoy y mañana. Cierra y abre Pawly para verificar que se conserva todo. Si están habilitados los adjuntos, prueba una foto y un audio sin datos personales. Si algo falla, indica los pasos, qué esperabas, qué ocurrió, el modelo de iPhone y la versión de iOS. No incluyas contraseñas ni tokens.

5. **Internos**. En TestFlight → Internal Testing → + crea un grupo, añade la compilación y selecciona usuarios de App Store Connect con acceso a la app. Hasta 100. No concedas acceso administrativo a amistades para probar.
6. **Externos**. Crea primero un grupo interno. En External Testing → + crea el grupo, añade la compilación, completa Test Information y envíala a Beta App Review cuando corresponda. Tras la aprobación invita por correo o usa un enlace público con límite de plazas. Hasta 10.000 personas. Cada compilación dura hasta 90 días. Consulta la [referencia de TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/).
7. Cada persona instala TestFlight, acepta la invitación e instala Pawly. Para informar de problemas puede usar **Enviar comentarios de la beta** o hacer una captura y compartirla con el desarrollador. Revisa TestFlight → Feedback → Screenshots y Crashes, vincula cada fallo a la compilación y retira las versiones defectuosas.

## Ensayo de distribución sin firma

Desde `ios`, la siguiente secuencia genera un proyecto separado, compila para simulador y no archiva ni sube símbolos. No abras esta variante para probar con Personal Team.

```sh
python3 ReleaseOptions/prepare.py --apns --crashlytics
xcodegen generate --spec .pawly-distribution/project.json --project-root . --project . --no-env
xcodebuild -project PawlyDistribution.xcodeproj -scheme PawlyDistribution \
  -configuration Distribution -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

Sin membresía, certificado de distribución y perfil compatible no podrás instalar esta variante en un iPhone ni subirla a TestFlight. La compilación de dispositivo exige también el plist de producción y la configuración correspondiente. Que el simulador compile no verifica firma, App Attest, APNs, entrega de informes ni simbolicación de dSYM.
