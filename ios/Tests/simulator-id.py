"""Select an available iPhone from the newest installed iOS simulator runtime."""
import json
import subprocess

inventory = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
choices = []
for runtime, devices in inventory["devices"].items():
    if ".iOS-" not in runtime:
        continue
    version = tuple(int(n) for n in runtime.split(".iOS-")[-1].split("-"))
    for device in devices:
        if device["isAvailable"] and device["name"].startswith("iPhone"):
            choices.append((version, device["name"], device["udid"]))
if not choices:
    raise SystemExit("No available iPhone simulator")
# Use the compact 375 × 667 point viewport for accessibility and navigation tests.
se = "com.apple.CoreSimulator.SimDeviceType.iPhone-SE-3rd-generation"
for runtime in sorted(inventory["devices"], reverse=True):
    devices = inventory["devices"][runtime]
    if ".iOS-" not in runtime:
        continue
    for device in devices:
        if device.get("isAvailable") and device.get("deviceTypeIdentifier") == se:
            print(device["udid"])
            raise SystemExit
    created = subprocess.run(["xcrun","simctl","create","Pawly SE accessibility",se,runtime],
                             capture_output=True,text=True)
    if created.returncode == 0:
        print(created.stdout.strip())
        raise SystemExit
print(max(choices)[2])
