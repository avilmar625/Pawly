# Capturas de Pawly para App Store Connect

El script usa XCUITest con Firebase de demostración en localhost y dos simuladores temporales. No usa la cuenta del titular, no firma para distribución y no publica en App Store Connect. Los tests de captura solo se compilan cuando el script activa su condición en PawlyUITests. No alargan el CI de los pushes.

## Ejecución en un Mac

Necesitas Xcode con un runtime iOS compatible con iPhone 16 Pro Max e iPad Pro de 13 pulgadas M4, XcodeGen, Firebase CLI, Java para Firestore y Python 3. Cierra otros emuladores en los puertos 8080 y 9099. Desde la raíz de la rama, elige una de estas opciones.

| Comando | Idiomas |
| --- | --- |
| `bash ios/Tests/app-store-screenshots.sh` | Español e inglés |
| `bash ios/Tests/app-store-screenshots.sh all` | Español, inglés, catalán, alemán, euskera, francés y portugués |
| `bash ios/Tests/app-store-screenshots.sh ca pt` | Solo los idiomas indicados |
| `PAWLY_STORE_IPAD_ONLY=1 bash ios/Tests/app-store-screenshots.sh all` | Solo iPad en los siete idiomas |

Durante las capturas de iPad, el simulador de demostración oculta la barra de estado para que no aparezca la fecha en el idioma del sistema. Se conserva el tamaño nativo y el calendario permanece visible. La opción solo está disponible en Debug con emuladores locales.

El resultado está en `build/AppStore-AAAAMMDD-HHMMSS/<idioma>/<dispositivo>/`. Cada carpeta contiene Hoy, Agenda, Salud y Diario. El exportador exige los cuatro PNG originales de XCTest a 1320 × 2868 o 2064 × 2752 y rechaza duplicados, ausencias o medidas distintas. No cambia la escala. Los archivos temporales se eliminan al terminar.

La app usa sus catálogos de traducción. Los títulos y notas que escribiría una persona se cargan desde datos ficticios localizados. Las fechas son relativas al día de la ejecución. Revisa las capturas antes de subirlas, en especial recortes de texto, avisos del sistema y contenido pendiente de cargar. Para reutilizar las cachés locales puedes indicar rutas absolutas mediante `PAWLY_STORE_DERIVED_DATA` y `PAWLY_STORE_PACKAGES`.
