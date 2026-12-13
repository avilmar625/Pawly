"""Conservative union of independently built Xcode coverage reports for the same revision."""
import json
from pathlib import Path
import sys


def functions(report):
    apps = [t for t in report["targets"] if t["name"] == "Pawly.app"]
    if len(apps) != 1:
        raise ValueError("Expected one Pawly.app per suite")
    app = apps[0]
    rows = {}
    for file in app["files"]:
        for fn in file["functions"]:
            key = (file["path"], fn["lineNumber"], fn["name"], fn["executableLines"])
            if key in rows or not 0 <= fn["coveredLines"] <= key[-1]:
                raise ValueError("Ambiguous function identity or invalid count")
            rows[key] = fn["coveredLines"]
    if (sum(key[-1] for key in rows) != app["executableLines"]
            or sum(rows.values()) != app["coveredLines"] or not rows):
        raise ValueError("Incomplete function counts")
    return rows


def combine(reports):
    suites = [functions(report) for report in reports]
    if not suites or any(s.keys() != suites[0].keys() for s in suites):
        raise ValueError("Coverage suites must instrument the same application functions")
    # Take the best single hit count per function. Never sum overlapping executions.
    # Different paths within one function can only make this underestimate the union.
    return {"targets": [{"name": "Pawly.app",
                         "coveredLines": sum(max(s[k] for s in suites) for k in suites[0]),
                         "executableLines": sum(k[-1] for k in suites[0])}]}


if __name__ == "__main__":
    print(json.dumps(combine(json.loads(Path(arg).read_text()) for arg in sys.argv[1:])))
