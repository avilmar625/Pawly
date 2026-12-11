# Operar el borrado de una cuenta Pawly

Una confirmación desde iOS crea `accountDeletionJobs/{uid}`. Las reglas exigen que la identidad coincida con el UID y que la autenticación sea reciente. Las solicitudes históricas en `accountDeletionRequests`, incluidas las creadas por el flujo de Android, siguen el circuito de revisión manual. Desde fuera de la aplicación, la persona puede solicitar la eliminación al buzón publicado en `/support`; soporte debe comprobar la titularidad antes de actuar.

## Qué hace el cron

El Worker consulta hasta tres trabajos vencidos por minuto. Inhabilita la identidad en Auth y espera 65 minutos para dar tiempo a que caduquen los tokens existentes. Después recorre los prefijos de medios del propietario, las consultas de documentos relacionados y el árbol privado. Conserva los mensajes ajenos y revisa subcolecciones incluso debajo de documentos padre ausentes. Finalmente elimina la identidad y el trabajo. En Cuenta y privacidad se pueden consultar los estados en cola, en proceso y en reintento mientras el usuario conserva acceso.

El recorrido y las escrituras avanzan en el mismo commit con una precondición sobre la versión del trabajo. Un fallo programa un reintento a los cinco minutos. No adelantes `nextAt`, borres el cursor ni elimines un trabajo en curso para forzar su terminación. Si un trabajo sigue reintentándose, revisa IAM, índices, credenciales de Cloudinary, salud del proveedor y límites del Worker. Los nombres de los secretos y los comandos por entorno están en la [guía de operación](IOS_FASE2_OPERACIONES.md).

## Ensayo repetible

Desde la raíz, con Firebase CLI, Java y Node 22:

```sh
firebase emulators:exec --config firebase.ios-tests.json --only auth,firestore --project demo-pawly 'node --experimental-strip-types backend/cloudflare-worker/tests/account-deletion.integration.mts'
```

Con dos trabajos y 1.024 documentos de historial adicionales, la implementación de partida seguía incompleta tras 201 llamadas a `deletionTick`. El nuevo cron terminó en el minuto simulado 132 (contando desde cero), con un máximo de 41 escrituras en un commit y 44 subpeticiones en una invocación, además del posible intercambio OAuth. El reloj se avanza en la prueba. El volumen, la profundidad de subcolecciones, otras solicitudes y los errores de red cambian el plazo en servicio.

El ensayo usa Firebase Auth y Firestore de demostración y una respuesta simulada de Cloudinary. En staging, comprueba la eliminación real de un medio de prueba y la conservación de otro de una segunda cuenta. Comprueba también el consumo de CPU con el plan Workers Free antes de publicar.
