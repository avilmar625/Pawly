# Preparar y probar el backend de Pawly

Todos los comandos de puesta en marcha de esta guía apuntan a **staging**. Producción conserva el proyecto Firebase `pawly-83dca`, la app `com.alexvilarrubla.pawly` y el Worker `pawly-api`. Elige Spark en Firebase y Workers Free en Cloudflare. Si una consola solicita asociar facturación, detén ese paso.

## 1. Crear el entorno de pruebas en Firebase

1. Crea un proyecto Firebase Spark independiente. Anota su **ID** y su **número de proyecto** en Configuración del proyecto → General. Crea la base Firestore **(default)** en modo nativo y con reglas de producción. En Authentication activa Correo/contraseña y Google y elige el correo de asistencia.
2. En ese proyecto registra iOS con `com.alexvilarrubla.pawly.dev` y Android con `com.pawly.app.dev`. Para Google en Android registra la huella SHA de la firma de pruebas. Anota los dos **ID de aplicación Firebase**, con formato `1:número:ios:…` y `1:número:android:…`.
3. Descarga el plist de **esa app iOS** tras activar Google y guárdalo como `ios/Pawly/FirebaseDevelopment.plist`. Copia `ios/Config.example.xcconfig` a `ios/Config.staging.local.xcconfig`. Introduce `CLIENT_ID` y `REVERSED_CLIENT_ID` del plist en `GOOGLE_CLIENT_ID` y `GOOGLE_REVERSED_CLIENT_ID`. Rellena `PAWLY_FIREBASE_PROJECT_ID` con el ID de staging y `CLOUDINARY_CLOUD_NAME` con el nombre público del entorno de medios de pruebas. Usa esta línea exacta para el Worker:

   ```xcconfig
   PAWLY_BACKEND_URL = https:/$()/pawly-api-staging.alexvilarrubla619.workers.dev
   ```

4. Guarda el JSON de Android de pruebas en `app/src/debug/google-services.json`. Release utiliza `app/src/release/google-services.json` del proyecto original. En iOS Release se conservan `ios/Pawly/GoogleService-Info.plist` y `ios/Config.local.xcconfig`, con el origen `https:/$()/pawly-api.alexvilarrubla619.workers.dev`. Mantén los archivos locales fuera de Git.
5. Desde la raíz de tu copia ejecuta lo siguiente, sustituyendo el valor de la variable por tu proyecto de pruebas real:

   ```sh
   export PAWLY_STAGING_PROJECT='id-real-del-proyecto-de-pruebas'
   firebase login
   firebase deploy --only firestore:rules,firestore:indexes --project "$PAWLY_STAGING_PROJECT"
   (cd ios && xcodegen generate)
   ```

6. En Firebase → App Check registra las aplicaciones. En Debug se usa el proveedor de depuración en ambos clientes. En iOS activa `-FIRDebugEnabled` en los argumentos del esquema si necesitas ver el token de depuración en la consola. Ejecuta Debug, copia el token mostrado y regístralo en **Manage debug tokens** de esa aplicación de staging. En Android se obtiene del registro de `DebugAppCheckProvider`. Estos tokens son secretos, revocables y exclusivos de staging. Prueba la lectura y escritura de un cuidado con una cuenta verificada. Cuando aparezcan solicitudes verificadas en la consola, activa **Enforcement** para Cloud Firestore de staging. La autenticación conserva sus proveedores actuales. [Proveedor de depuración iOS](https://firebase.google.com/docs/app-check/ios/debug-provider) · [Android](https://firebase.google.com/docs/app-check/android/debug-provider)

## 2. Preparar Cloudflare Workers Free

1. En `backend/cloudflare-worker/wrangler.toml`, dentro de `[env.staging.vars]`, sustituye los marcadores `FIREBASE_PROJECT_ID`, `FIREBASE_PROJECT_NUMBER` y `APP_CHECK_APP_IDS`. Este último contiene los dos ID de aplicación Firebase de staging separados por coma. Empieza en staging con `APP_CHECK_MODE = "monitor"` y pasa a `enforce` tras comprobar los tokens en ambas apps. Comprueba en tu cuenta que los espacios de cuotas 82510–82512 están disponibles. El nombre del Worker debe ser `pawly-api-staging` y el subdominio de la cuenta `alexvilarrubla619`.
2. Crea en staging una cuenta de servicio exclusiva del Worker. Concede acceso de lectura/escritura de documentos (Cloud Datastore User), los permisos de Auth para consultar, inhabilitar y eliminar cuentas y el permiso de envío FCM si lo pruebas. En el gestor de Cloudinary usa credenciales de un entorno **aislado de pruebas**. Si tu cuenta gratuita no te permite aislar los medios, deja pendiente esa prueba. Usa una clave aleatoria independiente para `PHONE_DISCOVERY_HMAC_SECRET`. Conserva las credenciales en tu gestor de secretos.
3. Desde el repositorio:

   ```sh
   cd backend/cloudflare-worker
   npm ci
   npx wrangler login
   npx wrangler whoami
   node check-environment.mjs staging
   npx wrangler secret put SUPPORT_EMAIL --env staging
   npx wrangler secret put FIREBASE_CLIENT_EMAIL --env staging
   npx wrangler secret put FIREBASE_PRIVATE_KEY --env staging
   npx wrangler secret put PHONE_DISCOVERY_HMAC_SECRET --env staging
   npx wrangler secret put CLOUDINARY_CLOUD_NAME --env staging
   npx wrangler secret put CLOUDINARY_API_KEY --env staging
   npx wrangler secret put CLOUDINARY_API_SECRET --env staging
   npm run deploy:staging
   curl -fsS https://pawly-api-staging.alexvilarrubla619.workers.dev/health
   ```

   Confirma el nombre **pawly-api-staging** si Wrangler propone crear el Worker al introducir el primer secreto. Abre también `/support`, `/privacy`, `/terms` y `/delete-account`. El valor de `SUPPORT_EMAIL` es el buzón público que se muestra en las tres rutas. Usa un buzón que leas y verifica el enlace de correo. Para cambiarlo, repite `wrangler secret put SUPPORT_EMAIL --env staging`. Al preparar otro entorno, configura allí su propio valor. El endpoint de salud es público. Con una cuenta de prueba comprueba también una subida y la lectura desde otra cuenta: eso verifica autenticación, App Check y los permisos reales de medios. El cron de staging procesa solicitudes de borrado confirmadas en su propio proyecto cada minuto.
4. El Worker valida el token firmado de App Check y la identidad de Firebase. Los límites son 12 subidas, 60 búsquedas del Worker y 90 solicitudes de push por UID y minuto, aproximados por ubicación Cloudflare. Al superar el límite devuelve HTTP 429 con una espera de 60 segundos. Las búsquedas locales y las consultas directas de Firestore tienen otro recorrido. [Límites por usuario](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/) · [Límites de Workers](https://developers.cloudflare.com/workers/platform/limits/)

## 3. Copia y restauración en staging

La copia utiliza la API de documentos de Firestore con una hora de lectura común y un archivo SQLite local. Incluye subcolecciones, incluso debajo de documentos padre ausentes, y conserva los tipos de los campos. Quedan fuera las identidades de Authentication, los binarios de Cloudinary y la configuración IAM. Las reglas e índices se recuperan de Git. La exportación administrada de Firebase requiere facturación. [Exportaciones administradas](https://firebase.google.com/docs/firestore/manage-data/export-import)

En el Mac instala Python 3.9 o posterior y Google Cloud CLI. Para la **lectura** asigna al operador Cloud Datastore Viewer y Monitoring Viewer en el proyecto de origen. Para restaurar, concede Cloud Datastore User únicamente en el destino. Usa un volumen privado con FileVault o cifrado equivalente. Desde la raíz:

```sh
gcloud auth application-default login
gcloud auth application-default set-quota-project "$PAWLY_STAGING_PROJECT"
archive="$HOME/Library/Application Support/Pawly/ensayo-$(date +%Y%m%d-%H%M%S).sqlite"
python3 -B tools/operations/firestore_snapshot.py export "$archive" --project "$PAWLY_STAGING_PROJECT"
```

El operador necesita `serviceusage.services.use` en los proyectos que consulta. Puedes conceder Service Usage Consumer en esos proyectos de pruebas. Para el ensayo crea un **segundo** proyecto Spark de restauración con Firestore vacío, sin Worker, cron ni clientes conectados. Usa mascotas y cuentas ficticias en el origen. Apunta la variable al segundo proyecto y ejecuta:

```sh
export PAWLY_RESTORE_PROJECT='id-real-del-proyecto-de-restauracion'
python3 -B tools/operations/firestore_snapshot.py restore "$archive" --project "$PAWLY_RESTORE_PROJECT"
```

La herramienta comprueba la huella SHA-256 antes de escribir, rehúsa restaurar sobre producción o el origen y verifica rutas, campos y total al finalizar. Permite reanudar una restauración idéntica e interrumpe la operación ante documentos distintos. El ensayo manual dispone de un presupuesto predeterminado de 20 000 solicitudes por ejecución. Si los recuentos de una copia grande requieren más, revisa la cuota disponible y ajusta `--max-requests` de forma explícita antes de reanudar. Comprueba en la consola del destino una mascota, su historial y sus adjuntos de demostración. Las referencias de tipo Firestore al proyecto original se adaptan al destino. Los URL de medios y los UID conservan sus valores. Mantén los trabajos restaurados de `accountDeletionJobs` aislados de procesadores y revisa las supresiones de cuenta posteriores a la copia antes de cualquier recuperación con datos reales.

## 4. Programar copias y alertas en tu Mac

La consulta horaria avisa al alcanzar el 80 % de los umbrales diarios de Firestore (50 000 lecturas, 20 000 escrituras y 20 000 borrados) y Workers Free (100 000 solicitudes **de toda la cuenta**). Usa el día del Pacífico para Firestore y UTC para Cloudflare. Las métricas pueden llegar con retraso. El aviso mide consumo y no impone un tope de facturación. La protección económica de esta configuración es mantener ambas cuentas en su plan gratuito. [Cuotas de Firestore](https://firebase.google.com/docs/firestore/quotas) · [Métricas de Firestore](https://docs.cloud.google.com/monitoring/api/metrics_gcp_d_h)

1. Comprueba que Cloud Monitoring API está disponible en el proyecto de staging. En Cloudflare crea un API token limitado a **Account Analytics: Read** en esa cuenta. En Acceso a Llaveros del Mac crea un ítem de contraseña genérica cuyo nombre de servicio sea `Pawly-Cloudflare-Analytics`, con el token como contraseña. Anota también el Account ID de 32 caracteres de Cloudflare. Permite las notificaciones de macOS al probar la tarea.
2. Desde una copia del repositorio que mantendrás en su ubicación, ejecuta primero una consulta y una copia de prueba:

   ```sh
   export PAWLY_CF_ACCOUNT='id-de-cuenta-cloudflare-de-32-caracteres'
   python3 -B tools/operations/operations.py usage --project "$PAWLY_STAGING_PROJECT" --account "$PAWLY_CF_ACCOUNT"
   python3 -B tools/operations/operations.py backup --project "$PAWLY_STAGING_PROJECT"
   python3 -B tools/operations/operations.py prepare-schedule --project "$PAWLY_STAGING_PROJECT" --account "$PAWLY_CF_ACCOUNT"
   ```

3. El último comando solo genera dos archivos. Para programarlos después de verificar lo anterior:

   ```sh
   agents="$HOME/Library/Application Support/Pawly/LaunchAgents"
   installed="$HOME/Library/LaunchAgents"
   mkdir -p "$installed"
   for task in backup usage; do
     file="app.pawly.$PAWLY_STAGING_PROJECT.$task.plist"
     install -m 600 "$agents/$file" "$installed/$file"
     launchctl bootstrap "gui/$(id -u)" "$installed/$file"
   done
   ```

   La copia diaria se programa a las **03:15, hora local**, y conserva las siete últimas copias completadas. macOS vuelve a cargar ambos archivos al iniciar sesión. Las tareas dependen del Mac, de la sesión y de las credenciales vigentes. Los logs se escriben en `~/Library/Application Support/Pawly/Backups/` y las copias en su subcarpeta por proyecto. Una copia consume cuota de lectura. El proceso diario limita cada intento a 8 000 documentos y 12 000 solicitudes HTTP. Un error o un límite conserva las copias previas. Ante fallos prolongados, revisa los registros y la retención de datos. Para detener las tareas:

   ```sh
   launchctl bootout "gui/$(id -u)/app.pawly.$PAWLY_STAGING_PROJECT.backup"
   launchctl bootout "gui/$(id -u)/app.pawly.$PAWLY_STAGING_PROJECT.usage"
   mv "$installed/app.pawly.$PAWLY_STAGING_PROJECT.backup.plist" "$agents/"
   mv "$installed/app.pawly.$PAWLY_STAGING_PROJECT.usage.plist" "$agents/"
   ```

## 5. Cuando autorices una publicación

Antes de distribuir, registra las apps originales en App Check del proyecto de producción con **App Attest** para iOS y **Play Integrity** para Android. En Apple Developer activa App Attest para el App ID principal y conserva Sign in with Apple. Actualiza el perfil de firma. Apple Sign In ya está integrado en Release, incluida la revocación al borrar la cuenta. Las pruebas físicas de Apple y Play Integrity requieren la firma y distribución adecuadas. [App Attest](https://firebase.google.com/docs/app-check/ios/app-attest-provider) · [Play Integrity](https://firebase.google.com/docs/app-check/android/play-integrity-provider) · [Preparar Sign in with Apple](IOS_FASE1_PUBLICACION.md)

La sección `env.production.vars` requiere los dos ID **de producción** en `APP_CHECK_APP_IDS`. Revisa con `node check-environment.mjs production` y `npx wrangler secret list --env production`. En el futuro, el despliegue explícito es `npm run deploy:production`. Conserva `monitor` durante la transición de clientes y revisa las métricas de Firestore y los eventos `app_check` del Worker. Aplica el criterio de siete días y del 99 % descrito en la [transición de App Check](../backend/cloudflare-worker/README.md#transición-de-app-check). Solo tras verificar ambos clientes reales cambia el Worker a `enforce` y activa la aplicación obligatoria de App Check en Firestore. Mantén los tokens de depuración exclusivamente en staging. [Verificación de App Check en backend](https://firebase.google.com/docs/app-check/custom-resource-backend)
