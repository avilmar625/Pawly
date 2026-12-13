# Swift 6 y concurrencia estricta

Pawly, PawlyIntegrationTests y PawlyUITests usan el modo de lenguaje Swift 6 con `SWIFT_STRICT_CONCURRENCY=complete`. Los contratos que lanza `bash ios/Tests/run.sh` también se compilan en Swift 6. XcodeGen lee la configuración de `ios/project.yml`.

## Verificación local

Se compiló para simulador con servicios locales de demo-pawly. Pasaron 52 pruebas de integración, incluidas las transacciones concurrentes, la restauración y la paginación. El código de preparación de las pruebas de interfaz y los documentos de chat permanece en el actor principal. La prueba de transacciones refresca la sesión de Firebase sin transferir el objeto User entre actores.

## Avisos observados

- En Pawly/PawlyAppDelegate.swift, líneas 71 y 173, Firebase Messaging marca `token(completion:)` como obsoleto. Antes de cambiar el registro hay que comprobar la entrega a los destinatarios de iOS y Android con el Worker.
- En IntegrationTests/PawlyScreenLayoutTests.swift, línea 18, al medir PawlyMyPetView fuera de una escena real SwiftUI avisa de que SceneStorage usa su valor predeterminado. Esa prueba mide tamaño, no persistencia de escena.

Quedan separadas la validación del nuevo commit en GitHub y las pruebas de firma, notificaciones y sesión en un iPhone físico.
