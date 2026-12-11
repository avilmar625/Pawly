# Preparar la distribución de Pawly iOS

## Apple y Firebase Authentication

1. Para las pruebas gratuitas en tu iPhone abre el esquema Pawly en Debug con tu Personal Team. Debug utiliza correo y Google. Para distribuir en App Store y probar el proveedor Apple el titular necesita el Apple Developer Program, cuyo precio oficial es 99 USD por año o el equivalente local. [Apple Developer Program](https://developer.apple.com/programs/whats-included/)
2. En Apple Developer → Certificates, Identifiers & Profiles → Identifiers, abre el App ID explícito `com.alexvilarrubla.pawly`. Activa **Sign in with Apple**, configúralo como App ID principal y guarda. En Identifiers crea un **Services ID** disponible, por ejemplo `com.alexvilarrubla.pawly.signin`, activa la misma capacidad y asócialo al App ID principal.
3. En Firebase Console → Authentication → Sign-in method → Apple copia la URL de retorno indicada para tu proyecto. Para el dominio estándar del proyecto actual es `https://pawly-83dca.firebaseapp.com/__/auth/handler`. Registra el dominio y esa URL exacta en la configuración web del Services ID. En Apple Developer → Keys crea una clave con Sign in with Apple para el mismo App ID. Guarda el archivo .p8 en tu gestor de secretos. En Firebase introduce el Services ID, Team ID, Key ID y la clave privada en el proveedor Apple y actívalo. Estos valores de OAuth permiten también la revocación al borrar la cuenta. [Firebase y Apple](https://firebase.google.com/docs/auth/ios/apple)
4. Si envías correo a cuentas que ocultan su dirección, registra en Apple Developer → Services → Sign in with Apple for Email Communication el remitente real de Firebase, normalmente `noreply@pawly-83dca.firebaseapp.com`, o tu dominio personalizado ya autenticado. [Relay privado](https://developer.apple.com/help/account/capabilities/configure-private-email-relay-service)
5. En tu copia actualizada ejecuta `cd ios && xcodegen generate`. Abre Pawly.xcodeproj, selecciona el equipo del programa en Signing & Capabilities y firma en automático. Para probar con tu iPhone elige Edit Scheme → Run → Build Configuration → Release. Comprueba alta con «Ocultar mi correo», cierre, segundo acceso y borrado con una **cuenta de prueba**. Verifica que Google y correo continúan funcionando. Para volver a la firma personal usa Debug.
6. Antes de enviar la ficha, completa el domicilio profesional aplicable en las dos páginas legales, revisa los datos de identificación y asegúrate de recibir el correo público. En App Store Connect crea o abre la ficha con el mismo bundle ID y completa privacidad con el informe del archivo Release. Usa la URL del Worker de producción terminada en `/privacy`. [Borrador de etiquetas](IOS_APP_STORE_PRIVACY.md)

## Despliegue del backend por el titular

Configura primero [el entorno de prueba, App Check y sus copias](IOS_FASE2_OPERACIONES.md). Las variables de la copia de producción identifican el proyecto `pawly-83dca`. Comprueba el proyecto y la cuenta de Cloudflare antes de ejecutar estos comandos. Una vez desplegado el cron, las **nuevas confirmaciones explícitas** habilitan borrados reales. Las solicitudes antiguas de revisión siguen siendo manuales.

1. En IAM de Google Cloud, concede a la cuenta de servicio del Worker acceso de lectura/escritura a Firestore (incluidas las consultas de grupo y la enumeración de subcolecciones) y permisos `firebaseauth.users.update` y `firebaseauth.users.delete` en el proyecto adecuado. Conserva los permisos de envío FCM si ya los utiliza. Para los dos permisos de Auth puede utilizarse un rol personalizado en lugar de conceder administración del proyecto.
2. Desde la raíz, para el despliegue de producción autorizado por el titular:

```sh
firebase deploy --only firestore:rules,firestore:indexes --project pawly-83dca
cd backend/cloudflare-worker
npm ci
npx wrangler whoami
npx wrangler secret list --env production
```

3. Completa los secretos que falten con los siguientes comandos interactivos. Usa la misma cuenta Cloudinary cuyos medios identifica `CLOUDINARY_CLOUD_NAME` en iOS. Conserva los valores existentes cuando ya sean correctos.

```sh
npx wrangler secret put SUPPORT_EMAIL --env production
npx wrangler secret put FIREBASE_CLIENT_EMAIL --env production
npx wrangler secret put FIREBASE_PRIVATE_KEY --env production
npx wrangler secret put CLOUDINARY_CLOUD_NAME --env production
npx wrangler secret put CLOUDINARY_API_KEY --env production
npx wrangler secret put CLOUDINARY_API_SECRET --env production
npm run deploy:production
```

4. Espera a que los índices estén listos. Comprueba en Cloudflare → Worker → Triggers que el cron ejecuta cada minuto. Abre `/health`, `/privacy` y `/terms` en el dominio desplegado. En `ios/Config.local.xcconfig` configura `PAWLY_BACKEND_URL` con ese origen HTTPS y el nombre público de Cloudinary. El formato de Xcode es `https:/$()/tu-worker.workers.dev`. Android usa `PAWLY_BACKEND_URL`. Las claves de API quedan exclusivamente en el servidor.
5. Con dos cuentas desechables sube una foto y un vídeo en un post y comprueba la lectura desde ambos clientes, el registro de propiedad y la retirada mediante moderación. Actualiza los clientes Android e iOS antes de desactivar los presets unsigned históricos en Cloudinary → Settings → Upload presets. Las versiones antiguas que dependan de ellos dejarán de poder subir nuevos medios tras desactivarlos; las URL existentes seguirán funcionando. La firma autoriza la **subida**; la visibilidad de los archivos ya publicados se rige por su modalidad de entrega.
6. Confirma la eliminación desde Cuenta y privacidad. Observa el trabajo en `accountDeletionJobs/{uid}`. El Worker deshabilita la identidad y espera 65 minutos a que caduquen los tokens antes de eliminar medios por prefijo y registros por páginas. Un error conserva el paso y programa reintento. Comprueba que desaparecen Auth, el perfil y sus subcolecciones, índice y recursos multimedia, el trabajo y los datos propios. Revisa que la segunda cuenta mantiene sus propios medios y mensajes. Ante fallos repetidos comprueba permisos IAM, índices y cuotas del proveedor en el Worker. No adelantes el contador del trabajo.
7. Accede al centro de moderación con una cuenta que ya tenga el claim administrativo. Comprueba retirada y cierre de una denuncia y que una cuenta ordinaria no pueda consultar la cola. [Procedimiento](IOS_MODERATION.md)

La prueba repetible del procesador usa exclusivamente Firebase de demostración en loopback y una respuesta simulada de Cloudinary. Desde la raíz:

```sh
firebase emulators:exec --config firebase.ios-tests.json --only auth,firestore --project demo-pawly 'node --experimental-strip-types backend/cloudflare-worker/tests/account-deletion.integration.mts'
```
