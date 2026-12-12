"""Enforce Pawly.app executable-line coverage from xcrun xccov's JSON report."""
import argparse
import json
import sys
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("report", type=Path)
parser.add_argument("--minimum", type=float, required=True, help="Minimum percent of Pawly.app lines covered")
args = parser.parse_args()
targets = [target for target in json.loads(args.report.read_text())["targets"] if target["name"] == "Pawly.app"]
if len(targets) != 1 or targets[0]["executableLines"] <= 0 or not 0 < args.minimum <= 100:
    sys.exit("Expected one instrumented application and a positive coverage threshold")
target = targets[0]
if not 0 <= target["coveredLines"] <= target["executableLines"]:
    sys.exit("Invalid covered line count for Pawly.app")
percent = 100 * target["coveredLines"] / target["executableLines"]
print(f"Pawly.app: {target['coveredLines']}/{target['executableLines']} executable lines ({percent:.2f}%).")
if percent < args.minimum:
    sys.exit(f"Application line coverage below {args.minimum:g}%")
