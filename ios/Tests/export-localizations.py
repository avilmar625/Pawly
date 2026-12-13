"""Generate review copies from the iOS catalogs without modifying the app."""
import csv
import json
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
output = root / "docs" / "traducciones"
languages = {"es": "español", "en": "inglés", "ca": "catalán", "de": "alemán",
             "eu": "euskera", "fr": "francés", "pt": "portugués"}
pattern = re.compile(r'("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*");')


def catalog(code):
    path = root / "ios" / "Pawly" / (code + ".lproj") / "Localizable.strings"
    values = {}
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        match = pattern.fullmatch(line)
        if not match:
            raise ValueError(f"{path}:{number} Invalid entry")
        key, value = map(json.loads, match.groups())
        if key in values or not value.strip():
            raise ValueError(f"{path}:{number} Duplicate key or empty value")
        values[key] = value
    return values


def export(name, header, rows):
    with (output / name).open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n", quoting=csv.QUOTE_ALL)
        writer.writerow(header)
        writer.writerows(rows)


catalogs = {code: catalog(code) for code in languages}
spanish = catalogs["es"]
for code, entries in catalogs.items():
    if entries.keys() != spanish.keys():
        raise ValueError(f"Different catalog keys in {code}")
output.mkdir(parents=True, exist_ok=True)
for code, language in languages.items():
    export(f"Pawly-{code}.csv", ["clave", "español", language if code != "es" else "español (revisión)"],
           ([key, value, catalogs[code][key]] for key, value in spanish.items()))

glossary = {
    "Mi perro": "Pestaña principal. Da acceso a todas las mascotas de la persona.",
    "Hoy": "Resumen diario de una mascota.",
    "Salud": "Sección de historial sanitario y cuidados.",
    "Diario": "Recuerdos y experiencias. Sustantivo.",
    "Agenda": "Calendario con eventos, cuidados y recordatorios.",
    "Galería": "Vista de fotos y vídeos de la mascota.",
    "Comunidad": "Publicaciones y perfiles.",
    "Explorar": "Búsqueda de lugares y servicios en el mapa.",
    "Más": "Pestaña de opciones adicionales.",
    "Mascota": "Animal de compañía, sin limitar la especie.",
    "Mascota perdida": "Animal que se está buscando.",
    "Calendario de cuidados": "Actuaciones previstas para una fecha.",
    "Rutinas de cuidado": "Pautas recurrentes, distintas de las tomas individuales.",
    "Añadir rutina": "Acción para definir una nueva pauta.",
    "Historial de cuidados": "Registro de actuaciones pasadas.",
    "Pasaporte sanitario": "Historial de salud de la mascota en Pawly.",
    "Ficha de emergencia": "Información de consulta rápida en una urgencia.",
    "Revisión": "Consulta veterinaria de control.",
    "Paseo": "Actividad cotidiana de la mascota.",
    "Vacuna": "Registro veterinario de vacunación.",
    "Medicación": "Tratamiento con medicamentos.",
    "Pendiente": "Actuación aún sin realizar.",
    "Atrasada": "Ya pasó la hora prevista de la actuación.",
    "Completada": "Actuación marcada como realizada.",
    "Recordatorios": "Avisos programados por la persona.",
    "Mensajes": "Conversaciones privadas.",
    "Ajustes": "Preferencias de la aplicación.",
    "Copia de seguridad": "Exportación de datos para poder restaurarlos.",
    "Cuenta y privacidad": "Gestión del perfil y de los datos personales.",
    "Solicitar eliminación de cuenta": "Inicio del proceso de borrado. No implica que haya terminado.",
}
export("Glosario.csv", ["clave", "contexto", *languages.values()],
       ([key, context, *(table[key] for table in catalogs.values())] for key, context in glossary.items()))
print(f"{len(spanish)} entries × {len(languages)} languages. {len(glossary)} glossary terms.")
