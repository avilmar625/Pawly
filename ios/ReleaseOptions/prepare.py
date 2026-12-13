"""Generate an optional XcodeGen specification only. No signing or network calls."""
import argparse
import json
from pathlib import Path
import plistlib
import subprocess

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / ".pawly-distribution"


def write_plist(name, values):
    path = OUT / name
    path.write_bytes(plistlib.dumps(values))
    return str(path.relative_to(ROOT))


def add_crashlytics(target, release):
    target["dependencies"].append({"package": "Firebase", "product": "FirebaseCrashlytics"})
    release.update({
        "OTHER_LDFLAGS": "$(inherited) -ObjC",
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_DEBUG_DYLIB": "NO",
    })
    dsym = "$(DWARF_DSYM_FOLDER_PATH)/$(DWARF_DSYM_FILE_NAME)"
    target["postBuildScripts"].append({
        "name": "Upload Distribution archive symbols to Firebase Crashlytics",
        "basedOnDependencyAnalysis": False,
        "runOnlyWhenInstalling": True,
        "inputFiles": [
            dsym,
            dsym + "/Contents/Resources/DWARF/$(PRODUCT_NAME)",
            dsym + "/Contents/Info.plist",
            "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/GoogleService-Info.plist",
            "$(TARGET_BUILD_DIR)/$(EXECUTABLE_PATH)",
        ],
        "script": """set -eu
[ "$CONFIGURATION" = Distribution ] && [ "$ACTION" = install ] && [ "$PLATFORM_NAME" = iphoneos ] || exit 0
exec "${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
""",
    })


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apns", action="store_true")
    parser.add_argument("--crashlytics", action="store_true")
    flags = parser.parse_args()
    if not (flags.apns or flags.crashlytics):
        parser.error("Choose --apns and/or --crashlytics explicitly")

    project = json.loads(subprocess.check_output(
        ["xcodegen", "dump", "--type", "json", "--spec", "project.yml", "--no-env"], cwd=ROOT
    ))
    target = project["targets"]["Pawly"]
    settings = target["settings"]
    # Use a separate project so SwiftPM cannot link Crashlytics into Debug or Release.
    project["name"] = "PawlyDistribution"
    project["options"]["defaultConfig"] = "Distribution"
    project["configs"] = {"Distribution": "release"}
    project["targets"] = {"Pawly": target}
    project["schemes"] = {"PawlyDistribution": {
        "build": {"targets": {"Pawly": "all"}},
        "archive": {"config": "Distribution"},
        "test": {"config": "Distribution", "targets": []},
        "run": {"config": "Distribution"},
        "profile": {"config": "Distribution"},
        "analyze": {"config": "Distribution"},
    }}
    target["configFiles"] = {"Distribution": target["configFiles"]["Release"]}
    release = settings["configs"]["Release"].copy()
    settings["configs"] = {"Distribution": release}
    info = plistlib.loads((ROOT / settings["base"]["INFOPLIST_FILE"]).read_bytes())
    if info.get("FirebaseMessagingAutoInitEnabled") is not False:
        parser.error("Review the default Firebase Messaging settings before proceeding")

    OUT.mkdir(exist_ok=True)
    if flags.apns:
        info["UIBackgroundModes"] = sorted(set(info.get("UIBackgroundModes", [])) | {"remote-notification"})
        entitlements = plistlib.loads((ROOT / release["CODE_SIGN_ENTITLEMENTS"]).read_bytes())
        entitlements["aps-environment"] = "production"
        release["CODE_SIGN_ENTITLEMENTS"] = write_plist("Distribution.entitlements", entitlements)

    if flags.crashlytics:
        add_crashlytics(target, release)

    info["FirebaseMessagingAutoInitEnabled"] = flags.apns
    info["FirebaseCrashlyticsCollectionEnabled"] = flags.crashlytics
    release["INFOPLIST_FILE"] = write_plist("Distribution.plist", info)
    (OUT / "project.json").write_text(json.dumps(project, indent=2) + "\n")


if __name__ == "__main__":
    main()
