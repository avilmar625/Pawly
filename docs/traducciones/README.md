# Revisión lingüística de Pawly para iOS

Cada archivo Pawly contiene una fila por clave. Abre el CSV en UTF-8 con la coma como separador y todas las columnas como texto. Conserva la clave y el español original. Escribe tu propuesta en la tercera columna y devuelve esa copia. En Pawly-es la última columna permite revisar también la redacción de partida.

| Código | Idioma |
| --- | --- |
| es | Español |
| en | Inglés |
| ca | Catalán |
| de | Alemán |
| eu | Euskera |
| fr | Francés |
| pt | Portugués |

Consulta [el glosario](Glosario.csv) para comparar cada término en contexto. Las traducciones reflejan la versión actual y están pendientes de revisión nativa. Mantén Pawly y los nombres de servicios. Conserva los marcadores de formato como `%@`, `%lld` y `%1$@`, las cifras, los saltos de línea y las direcciones web. Comprueba en especial singular y plural, la diferencia entre rutina y actuación, y la brevedad de las etiquetas en pantalla.

Las fuentes de la app están en `ios/Pawly/*.lproj/Localizable.strings`. Los CSV no se importan automáticamente. Después de incorporar las correcciones en los catálogos, ejecuta desde la raíz los dos comandos siguientes. El segundo reemplaza las copias de revisión, así que guarda las propuestas originales aparte.

```sh
python3 ios/Tests/check-localizations.py
python3 ios/Tests/export-localizations.py
```
