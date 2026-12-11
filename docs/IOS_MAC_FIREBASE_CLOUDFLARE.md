# Pawly en Mac: desarrollo iOS, Firebase y Cloudflare

Guía para la rama **`codex/ios-publicable-2026-12`**. Parte del commit `95fed797` de la rama de iOS.

## 1. Descargar y abrir la última rama

Si todavía no has clonado el repositorio:

```bash
git clone https://github.com/avilmar625/Pawly.git
cd Pawly
git switch codex/ios-publicable-2026-12
git pull --ff-only
```

Si ya lo tienes clonado:

```bash
cd /ruta/a/Pawly
git status
git fetch origin
git switch codex/ios-publicable-2026-12
git pull --ff-only
```

Antes de cambiar de rama, guarda o aparta cualquier cambio local que no quieras perder. Comprueba que estás en la rama correcta:

```bash
git branch --show-current
git log -1 --oneline
```

## 2. Preparar las herramientas del Mac

Instala Xcode desde la App Store o Apple Developer y abre Xcode al menos una vez para aceptar su licencia e instalar los componentes adicionales. Después, en Terminal:

```bash
xcodebuild -version
xcode-select -p
```

Instala Homebrew si todavía no lo tienes y las herramientas del proyecto:

```bash
brew install xcodegen node
npm install -g firebase-tools
```

El Worker se prueba con Node 22. Si tienes varias versiones de Node, usa Node 22 para esta carpeta.

## 3. Generar y abrir el proyecto iOS

Desde la raíz del repositorio:

```bash
cd ios
xcodegen generate
xcodebuild -resolvePackageDependencies -project Pawly.xcodeproj -scheme Pawly
open Pawly.xcodeproj
```

En Xcode:

1. Selecciona el proyecto **Pawly** y el target **Pawly**.
2. En **Signing & Capabilities**, selecciona tu equipo de Apple Developer y comprueba que Debug utiliza `com.alexvilarrubla.pawly.dev`.
3. Selecciona un simulador de iPhone y ejecuta la app.

Para compilar sin firmar, desde `ios/`:

```bash
xcodebuild -project Pawly.xcodeproj -scheme Pawly -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

XcodeGen genera el proyecto Xcode a partir de `ios/project.yml`. Si cambias ese archivo, vuelve a ejecutar `xcodegen generate`.

## Conectar Firebase, Cloudinary y Cloudflare

Debug usa un proyecto Firebase y un Worker de staging independientes. Los registros Release corresponden al proyecto original. Sigue los pasos para descargar los archivos de cada plataforma, introducir los ID de App Check y desplegar únicamente en el entorno elegido. [Configuración del backend y ensayo de recuperación](IOS_FASE2_OPERACIONES.md)

## 8. Firma gratuita y recordatorios locales

En el target **Pawly → Signing & Capabilities**, usa **Automatically manage signing** y selecciona tu equipo personal. Usa Debug con el identificador `com.alexvilarrubla.pawly.dev`. La rama se genera con los entitlements de un equipo personal y con el registro automático de Firebase Messaging desactivado. Para probar los avisos, permite las notificaciones de Pawly, programa un recordatorio de Agenda y lleva la app a segundo plano. Las notificaciones remotas en iOS quedan pospuestas. [Capacidades de Apple](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)

## 9. Orden recomendado para probar Pawly

Haz las comprobaciones en este orden para localizar los errores antes de probar toda la app:

1. **Compilación:** genera el proyecto con XcodeGen y compila para un simulador.
2. **Firebase:** inicia sesión con correo, registra una cuenta de prueba, comprueba la verificación, cierra sesión y vuelve a entrar. Revisa en Firebase Authentication que se creó el usuario y en Firestore que aparecen su nombre reservado y su perfil.
3. **Google Sign-In:** pruébalo después de confirmar los valores OAuth y el URL scheme de iOS.
4. **Mascotas compartidas:** utiliza dos cuentas verificadas. Crea una mascota con la primera, invita a la segunda como editor y vuelve a probar con rol lector. Comprueba que editor puede modificar y lector solo consultar.
5. **Cloudinary:** añade una foto de mascota y envía una foto y un vídeo de prueba en Comunidad o Mensajes. Comprueba que la URL se guarda y que aparece el índice `cloudinaryAssets` asociado al UID.
6. **Worker:** comprueba primero `/health`. Con dos cuentas de pruebas verifica que el mensaje aparece en la conversación abierta.
7. **Estados de notificación:** prueba con la app abierta, en segundo plano y cerrada; prueba desactivar y reactivar los avisos locales desde Ajustes.
8. **Regresión:** prueba muro, comentarios, likes, seguimiento, bloqueo, agenda, diario, pasaporte, gastos y copia de seguridad con dos usuarios cuando corresponda.

La compilación gratuita programa recordatorios locales. APNs y los tokens remotos de iOS quedan reservados para una futura configuración compatible.

## 10. Qué no debes dar por terminado todavía

- La app iOS compila para simulador, pero las credenciales reales, OAuth y Cloudinary se tienen que probar con tu configuración.
- El Worker está versionado, no se considera operativo hasta desplegarlo y añadir sus secretos.
- La búsqueda por número de teléfono utiliza el flujo PNV de Android; no está implementada como flujo equivalente en iOS. No actives verificación telefónica de producción ni servicios facturables para esta prueba.
- Los recordatorios locales de iOS no se convierten automáticamente en recordatorios sincronizados con Android.

**No publiques Pawly como terminada** hasta completar las pruebas en dispositivos reales, cerrar la eliminación integral de cuenta y revisar privacidad, moderación y configuración de producción.
