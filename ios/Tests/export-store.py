"""Export original XCTest PNGs only if every expected screenshot has native App Store dimensions."""
import argparse
import json
from pathlib import Path
import re
import shutil
import struct

SIZES = {"iphone": (1320, 2868), "ipad": (2064, 2752)}
SCREENS = ("01-today", "02-calendar", "03-health", "04-diary")
parser = argparse.ArgumentParser()
parser.add_argument("attachments", type=Path)
parser.add_argument("output", type=Path)
parser.add_argument("device", choices=SIZES)
parser.add_argument("languages", nargs="+", choices=("es", "en", "ca", "de", "eu", "fr", "pt"))
args = parser.parse_args()
expected = {(language, screen) for language in args.languages for screen in SCREENS}
files = {}
for test in json.loads((args.attachments / "manifest.json").read_text()):
    for item in test.get("attachments", []):
        match = re.search(r"PawlyStore-([a-z]{2})-(\d\d-[a-z]+)", item.get("suggestedHumanReadableName", ""))
        if not match:
            continue
        key = match.groups()
        if key in files or key not in expected:
            raise SystemExit(f"Duplicate or unexpected capture {key}")
        source = args.attachments / item["exportedFileName"]
        with source.open("rb") as png:
            header = png.read(24)
        if header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
            raise SystemExit(f"Invalid PNG {key}")
        size = struct.unpack(">II", header[16:24])
        if size != SIZES[args.device]:
            raise SystemExit(f"{args.device} {key} has size {size}, expected {SIZES[args.device]}")
        files[key] = source
if expected != files.keys():
    raise SystemExit(f"Missing screenshots {sorted(expected - files.keys())}")
for (lang, name), source in files.items():
    folder = args.output / lang / args.device
    folder.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, folder / (name + ".png"))
print(args.device, len(files), "screenshots", SIZES[args.device])
