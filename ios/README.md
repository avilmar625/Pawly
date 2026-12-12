# Pawly para iOS

[Auditoría por requisito, configuración y pruebas de noviembre de 2026](AUDITORIA_2026_11.md)

Port nativo SwiftUI que comparte Firebase/Firestore y Cloudinary con Android. La rama de accesibilidad es `codex/ios-publicable-2026-12-b`. Los cambios de estructura y producto continúan en `codex/ios-publicable-2026-12-c`. El cliente iOS vive en `ios/` y el código Android continúa en sus carpetas actuales. Para preparar el entorno completo en macOS, sigue [la guía de Mac, Firebase y Cloudflare](../docs/IOS_MAC_FIREBASE_CLOUDFLARE.md).

Consulta la [matriz de pruebas, TestFlight y ficha de tienda](../docs/IOS_PRUEBA_Y_FICHA.md) y las [capturas con texto grande](../docs/accesibilidad/).

## Funciones iOS incorporadas
- Acceso, registro, verificación y recuperación de contraseña con Firebase; inicio de sesión Google.
- Perfiles multi-mascota y selector persistente; invitaciones a compartir con roles editor/lector.
- Pasaporte sanitario filtrable, rutinas, diario sincronizado con editor plegable/filtros y hasta ocho fotografías, y exportación PDF.
- Comunidad con muro, categorías, multimedia, likes, comentarios, búsqueda de personas, seguimiento, bloqueo y denuncias.
- Mensajería en tiempo real con fotos/vídeos y confirmación de lectura.
- Perfil público editable: nombre, biografía, foto y privacidad.
- Explorar: búsqueda local de veterinarios, urgencias, parques, protectoras, playas, rutas, restaurantes y alojamientos pet-friendly; mapa, llamadas, indicaciones y favoritos.
- Aprender: guías y noticias RSS temáticas.
- Agenda de recordatorios locales con fecha/hora, repetición y notificaciones del sistema.
- Ajustes simple/elegante, modo oscuro, paletas, idioma preferido y notificaciones.
- Recordatorios locales compatibles con un Apple ID gratuito. Las notificaciones remotas de APNs/FCM están pospuestas para iOS. El Worker procesa las solicitudes confirmadas de eliminación.

## Firebase y medios en iOS

Para instalar en tu iPhone con Personal Team selecciona Debug y `com.alexvilarrubla.pawly.dev`. Configura el proyecto de pruebas con `Pawly/FirebaseDevelopment.plist` y `Config.staging.local.xcconfig`. Release utiliza `com.alexvilarrubla.pawly`, `Pawly/GoogleService-Info.plist` y `Config.local.xcconfig`. Descarga el archivo correspondiente antes de regenerar el proyecto con XcodeGen. [Pasos de Firebase, App Check y Cloudflare](../docs/IOS_FASE2_OPERACIONES.md)

## Backend
El Worker procesa los borrados confirmados y sirve las páginas de privacidad y condiciones. Sigue la [guía de publicación y configuración de Apple](../docs/IOS_FASE1_PUBLICACION.md).

## Compilar
Requisitos: macOS, Xcode 16+, Homebrew y XcodeGen.
```bash
cd ios
# Solo si no tienes configuración local: cp Config.example.xcconfig Config.local.xcconfig
xcodegen generate
open Pawly.xcodeproj
xcodebuild -project Pawly.xcodeproj -scheme Pawly -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```
CI compila el simulador; Firebase/Google/Cloudinary reales y las pruebas con dos cuentas deben validarse en dispositivo.

## Límites que deben validarse
- En mascotas compartidas, la agenda sincroniza el título, la fecha y la categoría. Notas, repetición, finalización y programación de avisos se conservan por dispositivo.
- Las push requieren APNs, Firebase Messaging, tokens registrados y el Worker de Cloudflare desplegado/configurado. Los avisos de mensajes validan la conversación y no incluyen el texto privado.
- Explorar usa MapKit; los resultados dependen de Apple Maps y de la zona.
- El idioma preferido queda guardado, pero no se ha traducido todavía todo el contenido.


La versión iOS incluye un cartel JPG de mascota perdida que se genera localmente y se comparte desde el dispositivo.
