#!/usr/bin/env python3
"""Read-only checks for Pawly Debug. Print labels only, never configuration values."""
import argparse
import json
import os
import plistlib
import shutil
import subprocess
from pathlib import Path
from xml.parsers.expat import ExpatError
from urllib.request import build_opener, HTTPRedirectHandler, Request

ROOT = Path(__file__).resolve().parents[2]
PROJECT = "pawly-staging-avilmar625"
ORIGIN = "https://pawly-api-staging.alexvilarrubla619.workers.dev"
BUNDLE = "com.alexvilarrubla.pawly.dev"
STAGING_WORKER = "pawly-api-staging"
MEDIA_SECRETS = {"CLOUDINARY_CLOUD_NAME", "CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET"}


def read(path):
    return path.read_text(encoding="utf-8") if path.is_file() else ""


def settings(text):
    pairs = {}
    for line in text.splitlines():
        if line.strip().startswith(("#", "//")) or "=" not in line:
            continue
        key, value = line.split("=", 1)
        pairs[key.strip()] = value.split("//")[0].strip().strip('"').replace("$()", "")
    return pairs


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def health():
    try:
        request = Request(ORIGIN + "/health", headers={"User-Agent": "PawlyStagingDoctor/1.0"})
        with build_opener(NoRedirect()).open(request, timeout=7) as response:
            data = json.loads(response.read(4096))
            if response.status != 200 or data.get("service") != "pawly-api" or data.get("status") != "ok":
                return False
            return "staging-kv" if data.get("media") == "staging-kv" else True
    except (OSError, ValueError, AttributeError):
        return False


def remote_rules():
    # Use the installed Firebase CLI session inside the process. Do not export credentials.
    cli = shutil.which("firebase")
    if not cli:
        return None
    script = """
    const base = process.argv[1], project = process.argv[2];
    const auth = require(base + '/auth.js');
    const rules = require(base + '/gcp/rules.js');
    (async () => {
      const account = auth.getGlobalDefaultAccount();
      if (!account) throw Error();
      await require(base + '/requireAuth.js').requireAuth({...account,project});
      const release = (await rules.listAllReleases(project)).find(
        item => item.name === 'projects/'+project+'/releases/cloud.firestore');
      if (!release) return console.log('missing');
      const files = await rules.getRulesetContent(release.rulesetName);
      const local = require('fs').readFileSync(process.argv[3],'utf8');
      console.log(files.some(f=>f.content.trim() === local.trim()) ? 'same' : 'different');
    })().catch(()=>process.exitCode=2)
    """
    try:
        lib = Path(cli).resolve().parents[1]
        run = subprocess.run(["node", "-e", script, str(lib), PROJECT, str(ROOT / "firestore.rules")],
                             capture_output=True, timeout=16, text=True)
        status = run.stdout.strip()
        return status if run.returncode == 0 and status in ("same", "different", "missing") else None
    except (OSError, subprocess.TimeoutExpired):
        return None


def media_bindings(root):
    """Wrangler lists binding names only. Never read or print credentials."""
    directory = root / "backend/cloudflare-worker"
    try:
        # --name plus --env can append a second staging suffix. Use the checked env.staging name.
        run = subprocess.run(
            ["./node_modules/.bin/wrangler", "secret", "list", "--config", "wrangler.toml",
             "--env", "staging", "--format", "json"], cwd=directory, capture_output=True, timeout=16,
            env={**os.environ, "WRANGLER_SEND_METRICS": "false", "CI": "true"})
        entries = json.loads(run.stdout) if run.returncode == 0 else None
        if isinstance(entries, list):
            return MEDIA_SECRETS.issubset(item.get("name") for item in entries if isinstance(item, dict))
    except (OSError, ValueError, TypeError, subprocess.TimeoutExpired):
        pass
    return None


def inspect(root, ping=health, rules=remote_rules, media=media_bindings):
    ios = root / "ios"
    plist = ios / "Pawly/FirebaseDevelopment.plist"
    try:
        values = plistlib.loads(plist.read_bytes())
        if not isinstance(values, dict):
            values = {}
    except (OSError, ValueError, plistlib.InvalidFileException, TypeError, OverflowError, ExpatError):
        values = {}
    conf = ios / "Config.staging.local.xcconfig"
    config = settings(read(ios / "Config.Development.xcconfig") + "\n" + read(conf))
    toml = read(root / "backend/cloudflare-worker/wrangler.toml")
    worker = settings(toml.partition("[env.staging.vars]")[2].split("[")[0])
    project = values.get("PROJECT_ID")
    client = values.get("CLIENT_ID")
    reverse = ".".join(reversed(client.split("."))) if isinstance(client, str) else ""
    valid = project == PROJECT and project != "pawly-83dca" and config.get("PAWLY_FIREBASE_PROJECT_ID") == project
    mode = worker.get("APP_CHECK_MODE")
    name = settings(toml.partition("[env.staging]")[2].split("[")[0]).get("name")
    staging = (valid and name == STAGING_WORKER and worker.get("FIREBASE_PROJECT_ID") == PROJECT
               and config.get("PAWLY_BACKEND_URL") == ORIGIN)
    status = ping() if staging else None
    kv = settings(toml.partition("[[env.staging.kv_namespaces]]")[2].split("[")[0])
    use_kv = kv.get("binding") == "STAGING_MEDIA" and bool(kv.get("id"))
    bindings = media(root) if staging and not use_kv else None
    result = [
        ("FirebaseDevelopment.plist legible", bool(values)),
        ("Bundle iOS de pruebas (.dev)", values.get("BUNDLE_ID") == BUNDLE),
        ("Config.staging.local.xcconfig presente", conf.is_file()),
        ("Proyecto Firebase de staging, separado de producción", valid),
        ("GOOGLE_CLIENT_ID coincide con CLIENT_ID", bool(client) and client == config.get("GOOGLE_CLIENT_ID")),
        ("GOOGLE_REVERSED_CLIENT_ID coincide con el plist y el cliente", bool(reverse) and
         values.get("REVERSED_CLIENT_ID") == reverse == config.get("GOOGLE_REVERSED_CLIENT_ID")),
        *([("Cloudflare KV activo en el Worker de pruebas", status == "staging-kv")] if use_kv else [
            ("Nombre de Cloudinary configurado en la app de pruebas", bool(config.get("CLOUDINARY_CLOUD_NAME"))),
            ("Tres secretos de Cloudinary presentes en el Worker de staging" if bindings is not None
             else "Verificar secretos de Cloudinary (configuración de staging, Wrangler o sesión)", bindings is True),
        ]),
        ("Worker y app usan el mismo proyecto y la app está admitida", valid and
         worker.get("FIREBASE_PROJECT_ID") == project and
         values.get("GOOGLE_APP_ID") in worker.get("APP_CHECK_APP_IDS", "").split(",") and
         values.get("GCM_SENDER_ID") == worker.get("FIREBASE_PROJECT_NUMBER")),
        ("App Check del Worker en la configuración local · " + (mode if mode in ("monitor", "enforce") else "sin definir"),
         mode in ("monitor", "enforce")),
        ("URL de staging", config.get("PAWLY_BACKEND_URL") == ORIGIN),
        ("Worker de staging /health", bool(status)),
        ("Reglas locales de Firestore", bool(read(root / "firestore.rules").strip())),
    ]
    state = rules() if valid else None
    result.append(({"same": "Reglas desplegadas en staging coinciden con el repositorio",
                    "different": "Actualizar las reglas desplegadas en staging",
                    "missing": "Desplegar reglas en staging"}.get(state, "Verificar reglas remotas (proyecto, CLI o sesión)"),
                   state == "same"))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="No consulta Firebase ni Cloudflare")
    offline = parser.parse_args().offline
    checks = inspect(ROOT, lambda: None, lambda: None, lambda root: None) if offline else inspect(ROOT)
    for label, good in checks:
        print("OK    " if good else "FALTA ", label)
    raise SystemExit(0 if all(value for _, value in checks) else 1)
