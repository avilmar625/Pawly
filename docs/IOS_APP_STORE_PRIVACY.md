# Información de privacidad para App Store Connect

En App Store Connect → Pawly → Privacidad de la app, usa las URL públicas del Worker de producción. La política y las condiciones se sirven en `/privacy` y `/terms` tras desplegar los recursos de `backend/cloudflare-worker/public`. Comprueba ambas sin iniciar sesión. Alex ha autorizado su nombre y su correo de soporte. Antes de publicar, completa la identidad y el domicilio profesional aplicable en los dos documentos y verifica las garantías de transferencia con tus proveedores.

| Categoría de Apple | Datos y finalidad previstos |
|---|---|
| Contacto e identificadores | Nombre, correo (incluido relay), teléfono opcional e identificador de usuario para cuenta, perfil y descubrimiento. Identificador de dispositivo/instalación según SDK. |
| Contactos | Se envía el número que la persona elige expresamente para buscar coincidencias. |
| Ubicación | Zona aproximada de avisos y coordenadas precisas que el usuario comparte. |
| Contenido del usuario | Fotos/vídeos, voz, mensajes, publicaciones, comentarios, datos de mascotas, fichas de cuidados y contenido de soporte. |
| Otros datos | Ajustes y registros sincronizados de la mascota, incluida la información de gastos que introduce su cuidador. |
| Diagnóstico y uso de SDK | Incluye Firebase App Check y el proveedor App Attest al revisar los datos de integridad del dispositivo y la finalidad de prevención de abuso. Firebase Auth, Firestore, Installations y Messaging declaran diagnóstico. Google Sign-In declara también otros datos de uso e identificadores para analítica. |

Los datos de cuenta y el contenido sincronizado están vinculados al usuario y tienen finalidad de funcionalidad de la app. Para cada SDK selecciona las finalidades y el vínculo que figuren en su manifiesto efectivo. El borrador no declara seguimiento publicitario ni dominios de tracking. El contenido exclusivamente local no se declara como recogido por el mero hecho de almacenarse en el iPhone.

En Xcode Organizer, selecciona el archivo Release y genera su Privacy Report. Compara los datos de Pawly, Firebase, Google Sign-In y las dependencias con esta tabla y con las opciones de la compilación enviada. El manifiesto propio identifica las preferencias mediante CA92.1 y los metadatos de archivos propios o elegidos por la persona mediante C617.1 y 3B52.1. El informe del archivo de distribución es la referencia final. [Apple](https://developer.apple.com/app-store/app-privacy-details/) · [Firebase](https://firebase.google.com/docs/ios/app-store-data-collection)
