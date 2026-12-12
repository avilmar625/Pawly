# Pendientes para activar Swift 6

Prueba local con Apple Swift 6.4.2, SDK de simulador y las dependencias de Debug. El análisis del módulo Pawly con `swiftc -frontend -typecheck -swift-version 6 -strict-concurrency=complete` reproduce 9 errores y 29 avisos. Se conserva `SWIFT_VERSION: 5.0` en el proyecto y en CI. Las líneas corresponden a la revisión con las columnas de iPad.

## Errores que bloquean la compilación

| Archivo y líneas dentro de Pawly | Motivo y corrección pendiente |
| --- | --- |
| FirestorePetRepository+Care.swift 143, 277, 358 | Las clausuras de terminación de los flujos capturan registros de escucha de Firestore que no son Sendable. Aislar el registro y la cancelación en el mismo actor y probar cancelación antes del primer evento. |
| PawlyAppDelegate.swift 8, dos protocolos | UNUserNotificationCenterDelegate y MessagingDelegate tienen requisitos fuera del actor principal. Aislar el punto de entrada y trasladar únicamente valores seguros al actor de UI. |
| PawlyCommunityPlacesView.swift 34, 36 y PawlyCommunityRepository.swift 110, 112 | Las lecturas concurrentes sacan Firestore del actor principal. Ejecutar las consultas dentro del aislamiento correspondiente y devolver modelos de valor. |

## Avisos

| Archivo y líneas | Diagnóstico |
| --- | --- |
| PawlyAppDelegate.swift 76, 171 | API de token obsoleta. Revisar la migración a register antes de activar FCM. |
| PawlyAppDelegate.swift 82–84, 135–136, 139–140, 156–157, 159–160, 174–176 | Capturas de User y UserDefaults y accesos al estado aislado desde callbacks. Pasar identificadores, volver al actor principal y comprobar la sesión vigente. |
| PawlyChatAvatar.swift 40 y PawlyPetRepository.swift 185 | Capturas del listener y de onError sin contrato Sendable. |
| PawlyContactPicker.swift 23, 25, 29 | El delegado accede a onCancel y onSelect fuera del actor principal. |
| FirestorePetRepository+Care.swift 4, PawlyAppDelegate.swift 4, PawlyChatAvatar.swift 3, PawlyCommunityPlacesView.swift 5 y PawlyCommunityRepository.swift 4 | Cinco sugerencias de importación de compatibilidad para Firebase. No se han silenciado los diagnósticos. |
| PawlyPlaceSearch.swift 31 y Screens/CommunityView.swift 200 | Variable y resultado sin usar. Independientes de concurrencia. |

## Segunda pasada exploratoria

En una copia temporal, después de aislar los nueve primeros errores, la generación de SIL detectó otros 23 diagnósticos. Estas posiciones son orientativas y deben volver a comprobarse tras corregir los bloqueos.

- Destrucción de los observadores de Auth en PawlySession y PawlyAppDelegate.
- Transferencia de usuarios, claims y peticiones de modificación de perfil en PawlyAppleSignIn, PawlySession, PawlyModerationView y Screens/PawlyProfileEditorView.
- Transferencia de la base de datos o de la clausura de transacción en FirestoreCommunityRepository+Social, FirestorePetRepository+Care, PawlyBackupView (dos transacciones), PawlySavedPlacesStore, PawlyCalendarExpenses, PawlyReminderStore, PawlyCommunityRepository y PawlyExploreExtras.
- Cruces del actor en PawlyCloudinaryUploader y las dos rutas de subida de PawlyAttachmentPicker.

## Validación de una futura migración

Desde ios, generar el proyecto habitual con XcodeGen. Esta comprobación futura compila con los dos ajustes temporales y no modifica el esquema.

```sh
xcodegen generate
xcodebuild -project Pawly.xcodeproj -scheme Pawly -configuration Debug \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO \
  SWIFT_VERSION=6 SWIFT_STRICT_CONCURRENCY=complete build
```

Antes de cambiar el valor por defecto, comprobar también Release, los targets de pruebas, los cambios de usuario, la cancelación de escuchas y las transacciones en los emuladores locales.
