"""Fetch only the designated staging plist. Preserve the local Cloudinary name."""
import json
import os
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path
from doctor import BUNDLE, ORIGIN, PROJECT, ROOT, read, settings


def firebase(*args):
    with tempfile.TemporaryDirectory() as work:
        result = subprocess.run(["firebase", *args, "--project", PROJECT, "--json", "--non-interactive"],
                                timeout=45, capture_output=True, cwd=work)
    if result.returncode:
        raise SystemExit("No se pudo consultar staging. Comprueba firebase login.")
    return json.loads(result.stdout)["result"]


def save(path, data):
    if subprocess.run(["git", "check-ignore", "-q", str(path)], cwd=ROOT).returncode:
        raise SystemExit("El archivo local debe estar ignorado por Git.")
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as temp:
        temp.write(data)
    os.replace(temp.name, path)


def main():
    ios = ROOT / "ios"
    plist = ios / "Pawly/FirebaseDevelopment.plist"
    config = ios / "Config.staging.local.xcconfig"
    app = next((r for r in firebase("apps:list") if r.get("namespace") == BUNDLE and r["platform"] == "IOS"), None)
    if not app:
        raise SystemExit("Falta la app de staging.")
    data = firebase("apps:sdkconfig", "ios", app["appId"])["fileContents"].encode()
    pl = plistlib.loads(data)
    if pl.get("BUNDLE_ID") != BUNDLE or pl.get("PROJECT_ID") != PROJECT or pl.get("GOOGLE_APP_ID") != app["appId"]:
        raise SystemExit("Identidad de staging incorrecta.")
    old = read(config)
    client = pl.get("CLIENT_ID", "")
    reverse = pl.get("REVERSED_CLIENT_ID", "")
    if bool(client) != bool(reverse) or reverse != ".".join(reversed(client.split("."))):
        raise SystemExit("Los identificadores de Google son incoherentes.")
    if not client and settings(old).get("GOOGLE_CLIENT_ID"):
        raise SystemExit("Activa Google en staging antes de sustituir tu cliente local.")
    fields = {"GOOGLE_CLIENT_ID": client, "GOOGLE_REVERSED_CLIENT_ID": reverse,
              "PAWLY_FIREBASE_PROJECT_ID": PROJECT, "PAWLY_BACKEND_URL": ORIGIN.replace("//", "/$()/")}
    if not config.exists():
        fields["CLOUDINARY_CLOUD_NAME"] = ""
    unchanged = [line for line in old.splitlines() if line.split("=", 1)[0].strip() not in fields]
    for key, value in fields.items():
        if key.startswith("GOOGLE_") and not re.fullmatch(r"[a-zA-Z0-9._-]*", value):
            raise SystemExit("Identificador de Google inválido.")
        unchanged.append(f"{key} = {value}".rstrip())
    save(plist, data)
    save(config, ("\n".join(unchanged) + "\n").encode())
    print("Configuración local actualizada. Regenera el proyecto con XcodeGen.")
    if not client:
        print("Falta activar Google en Firebase y repetir la sincronización.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError, plistlib.InvalidFileException):
        raise SystemExit("No se pudo actualizar la configuración local de pruebas.") from None
