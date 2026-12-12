"""Give each XCTest screenshot a stable review filename."""
import json
from pathlib import Path
import re
import shutil
import sys

source, destination = map(Path, sys.argv[1:])
destination.mkdir(parents=True, exist_ok=True)
manifest = json.loads((source / "manifest.json").read_text())
for test in manifest:
    for attachment in test.get("attachments", []):
        name = attachment.get("suggestedHumanReadableName", "")
        match = re.search(r"Pawly-AX5-(Hoy|Agenda|Comunidad|Explorar|Ajustes)(?![a-z])", name)
        if match:
            file = source / attachment["exportedFileName"]
            if file.suffix.lower() == ".png":
                shutil.copyfile(file, destination / (match[1] + ".png"))
