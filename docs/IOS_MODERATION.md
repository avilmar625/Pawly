# Atención de denuncias

Alex Vilarrubla recibe incidencias en el buzón público configurado en `SUPPORT_EMAIL` del Worker. El enlace «Contactar con soporte y moderación» lleva al contacto vigente. Revisa cada día el correo y Más → Aplicación → Centro de moderación con una cuenta verificada que tenga el claim administrativo. La cola muestra primero las 100 denuncias abiertas más antiguas. Actualiza la pantalla tras resolver una tanda. El objetivo operativo es revisar cada aviso dentro de 24 horas. Ante riesgo inmediato, prioriza el caso y dirige a quien denuncia a los servicios de emergencia locales.

1. Identifica el elemento por tipo e ID. Comprueba el contexto y la norma aplicable. Para un correo, acusa recibo y conserva solo la referencia necesaria en el expediente de soporte.
2. Según el caso, marca revisada, retira la publicación, lugar o evento, o restringe el perfil. El cliente iOS registra la decisión, la hora del servidor y el UID del moderador en la denuncia en el mismo lote que la acción sobre Firestore. El estado abierto se mantiene si falla ese lote. La retirada multimedia requiere el Worker. Revisa con el administrador de medios los enlaces externos o históricos sin índice.
3. Responde a través del canal disponible sin revelar la identidad de quien denunció. Una persona afectada puede solicitar revisión por correo. Registra el ID de la decisión original y el resultado en el expediente de soporte. Limita el acceso a moderadores y revisa la necesidad de conservación al cerrar.
4. Si el mismo usuario reincide o se necesita impedir el acceso, revisa el caso desde Firebase Authentication con la cuenta administrativa y aplica allí la suspensión que proceda. Usa el bloqueo en la app para que cada persona gestione el contacto con otra cuenta.

Android anterior guarda el estado y la fecha. Para el proceso de lanzamiento utiliza el centro iOS al resolver casos que requieran constancia del moderador y la medida concreta.
