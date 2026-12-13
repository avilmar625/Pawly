# APNs y Crashlytics para distribución de Pawly

Ambos están desactivados en el proyecto habitual. El generador opcional solo escribe archivos locales. No firma, no solicita permisos, no registra dispositivos y no envía símbolos. El proyecto estándar se sigue creando con `xcodegen generate` dentro de `ios`.

## Lo que necesitas de Apple Developer

- [ ] Membresía activa en el Apple Developer Program para distribuir. Para crear la clave APNs usa una cuenta Account Holder o Admin del mismo equipo que firma Pawly. Consulta el [alta de claves de Apple](https://developer.apple.com/help/account/keys/create-a-private-key/).
- [ ] En Account → Membership details, anota el **Team ID**. En Certificates, Identifiers & Profiles → Identifiers, abre el App ID explícito **com.alexvilarrubla.pawly**. Para APNs activa **Push Notifications**, guarda y conserva **Sign in with Apple** y **App Attest**. No cambies el identificador de Debug `com.alexvilarrubla.pawly.dev`.
- [ ] En Keys → +, selecciona **Apple Push Notifications service (APNs)** → Configure. Para TestFlight y App Store usa **Production** y limita la clave al tema de Pawly si está disponible. Si ya hay una clave válida para este tema y entorno, reutilízala. Guarda el **Key ID** y descarga el **.p8** una sola vez. Custódialo fuera del repositorio y de la app. Es independiente de la clave de acceso con Apple.
- [ ] En Xcode selecciona el equipo de distribución en Signing & Capabilities de Pawly. Con firma automática deja que Xcode renueve el perfil tras cambiar las capacidades. Con firma manual regenera el perfil de App Store Connect con el App ID y certificado de distribución del equipo. Comprueba en la app firmada que `aps-environment` sea `production` si has optado por APNs.
- [ ] **Crashlytics no requiere ninguna capacidad, clave o certificado adicional de Apple.** Sí requiere revisar la declaración de privacidad y los datos de diagnóstico antes de enviarla a revisión.

## Firebase y Worker

1. Revisa primero [los entornos y App Check](IOS_FASE2_OPERACIONES.md) y [el acceso con Apple](IOS_FASE1_PUBLICACION.md). En Firebase, proyecto `pawly-83dca`, comprueba el identificador de la app iOS y guarda su archivo local en `ios/Pawly/GoogleService-Info.plist` antes de generar el proyecto. No subas el archivo, las claves ni `Config.local.xcconfig` a Git.
2. **Solo APNs**. En Project settings → Cloud Messaging → Apple app configuration → APNs Authentication Key, carga el .p8 de producción, el Key ID y el Team ID en la app correcta. Comprueba que Firebase Cloud Messaging HTTP v1 esté habilitado y que la identidad del Worker pueda enviar con `cloudmessaging.messages.create` en ese proyecto. El Worker no necesita la clave de Apple. Consulta la [guía de FCM](https://firebase.google.com/docs/cloud-messaging/ios/get-started).
3. **Solo Crashlytics**. Selecciona la app iOS en Firebase → Crashlytics. Antes de activar la recogida automática revisa la [ficha de privacidad](IOS_APP_STORE_PRIVACY.md) y la política publicada, incluidos identificadores, datos de fallos y diagnósticos según el uso real. Si necesitas consentimiento previo, deja la opción desactivada hasta implementar ese flujo. No añadas correos, mensajes, ubicaciones ni datos de mascotas a los informes. No se añade Analytics. Consulta [instalación y símbolos](https://firebase.google.com/docs/crashlytics/ios/get-started) y [control de la recogida](https://firebase.google.com/docs/crashlytics/ios/customize-crash-reports).

## Activación futura, a cargo del titular

Cierra Xcode. Desde la raíz, ejecuta estos comandos solo cuando hayas completado los requisitos de las opciones elegidas. Puedes quitar cualquiera de las dos banderas. Si no quieres ninguna, usa el proyecto habitual.

```sh
cd ios
python3 ReleaseOptions/prepare.py --apns --crashlytics
xcodegen generate --spec .pawly-distribution/project.json --project-root . --project . --no-env
open PawlyDistribution.xcodeproj
```

- **APNs** configura exclusivamente Distribution con el entitlement de producción y el inicio de FCM. Se mantienen los permisos de iOS, la preferencia del usuario y el registro de tokens existente. Añade el modo de segundo plano remote-notification. No presupone la entrega ni habilita nuevos envíos del Worker.
- **Crashlytics** enlaza el SDK solo en el proyecto de distribución y habilita la recogida allí. Debug y Release del proyecto habitual siguen sin enlazar el SDK. La última fase del archivo de distribución utiliza los dSYM y la ruta estándar de Swift Package Manager en DerivedData. Conserva el archivo de Xcode y los símbolos. Evita una ruta de paquetes personalizada cuando archives.
- Vuelve a generar la variante después de actualizar el código o cambiar las opciones. Para regresar al proyecto habitual abre Pawly.xcodeproj. El archivo PawlyDistribution.xcodeproj se genera aparte para evitar que Swift Package Manager enlace Crashlytics en Debug o Release. Esto no modifica claves en Apple o Firebase ni cambia versiones que ya se hayan distribuido.

## Verificación posterior

1. Comprueba el número de compilación en App Store Connect. Selecciona el esquema PawlyDistribution y archiva con Distribution para dispositivo, valida la firma y distribuye primero a TestFlight interno.
2. Si activas APNs, acepta el permiso en un iPhone real y usa dos cuentas de prueba. Confirma la recepción y la apertura del destino con la app en segundo plano. Desactiva los avisos y cambia de cuenta. Verifica que el dispositivo ya no reciba mensajes del usuario anterior.
3. Si activas Crashlytics, verifica en una compilación interna aislada con el depurador desconectado que un fallo de prueba se simboliza tras reabrir la app. Comprueba en Firebase que no falten dSYM. No publiques código de fallo forzado.
4. Si falla alguna comprobación, vuelve a generar sin la opción afectada antes de preparar otra compilación. No hay un despliegue de Cloudflare ni un cambio de reglas de Firestore asociado a esta preparación.

## Si Firebase indica que faltan símbolos

En Xcode → Window → Organizer → Archives, localiza exactamente la compilación afectada. Con Show in Finder y Mostrar contenido del paquete busca la carpeta dSYMs. Compara los UUID de Firebase → Crashlytics → dSYMs con `dwarfdump --uuid` sobre el .dSYM. Solo si la fase automática no lo envió, usa las rutas de ese mismo archivo y del SDK descargado por Xcode. Desde ios, sustituye ambas rutas de ejemplo.

```sh
SDK="/ruta/a/DerivedData/PawlyDistribution-…/SourcePackages/checkouts/firebase-ios-sdk"
ARCHIVE="/ruta/al/archivo/Pawly.xcarchive"
"$SDK/Crashlytics/upload-symbols" -gsp "$PWD/Pawly/GoogleService-Info.plist" -p ios "$ARCHIVE/dSYMs"
```

Comprueba que Firebase deje de indicar el UUID ausente. La [guía de simbolicación de Firebase](https://firebase.google.com/docs/crashlytics/ios/get-deobfuscated-reports) también explica la carga desde la consola.
