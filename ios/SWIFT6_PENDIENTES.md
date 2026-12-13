# Concurrencia estricta

El target Pawly utiliza Swift 5 con SWIFT_STRICT_CONCURRENCY=complete. La prueba local de generación de SIL con Apple Swift 6.4.2 y las dependencias de Debug pasó en ambos modos de lenguaje (5 y 6). No sustituye a la compilación, firma ni pruebas con el Xcode de GitHub.

En el módulo de la app se pasó de 63 diagnósticos a dos avisos de API, sin avisos de aislamiento pendientes en ese compilador.

- Pawly/PawlyAppDelegate.swift:71 y :173. Firebase Messaging marca `token(completion:)` como obsoleto. El flujo actual requiere un token compatible con el Worker que utilizan iOS y Android. No cambiar al nuevo registro de instalaciones sin verificar el destinatario con FCM.

Mantener el idioma Swift 5 hasta validar el CI de la revisión con comprobación completa. Para probar el cambio futuro, en `ios/project.yml` cambiar únicamente `targets.Pawly.settings.base.SWIFT_VERSION` a `"6.0"`, regenerar con XcodeGen, verificar compilación y suites completas e inspeccionar las transacciones Firestore, cancelación de escuchas y cambios de cuenta. No desactivar la comprobación estricta ni ocultar avisos del SDK.
