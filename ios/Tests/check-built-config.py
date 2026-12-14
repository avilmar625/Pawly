"""Check the processed app configuration without printing values or credentials."""
import plistlib
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

bundle = Path(sys.argv[1])
with (bundle / "Info.plist").open("rb") as info:
    config = plistlib.load(info)
required = ["GIDClientID", "PAWLY_BACKEND_URL",
            "NSCameraUsageDescription", "NSMicrophoneUsageDescription",
            "NSPhotoLibraryUsageDescription", "NSLocationWhenInUseUsageDescription"]
staging = (config.get("CFBundleIdentifier") == "com.alexvilarrubla.pawly.dev"
           and config.get("PawlyFirebaseProject") == "pawly-staging-avilmar625"
           and config.get("PAWLY_BACKEND_URL") == "https://pawly-api-staging.alexvilarrubla619.workers.dev")
if not staging:
    required.append("CLOUDINARY_CLOUD_NAME")
errors = [key for key in required if not isinstance(config.get(key), str)
          or not config[key].strip() or "$(" in config[key]]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", str(config.get("CFBundleShortVersionString", ""))):
    errors.append("CFBundleShortVersionString (marketing version)")
if not re.fullmatch(r"[1-9][0-9]*(?:\.[0-9]+){0,2}", str(config.get("CFBundleVersion", ""))):
    errors.append("CFBundleVersion (build number)")
orientations = config.get("UISupportedInterfaceOrientations~ipad", config.get("UISupportedInterfaceOrientations", []))
for direction in ("Portrait", "PortraitUpsideDown", "LandscapeLeft", "LandscapeRight"):
    if "UIInterfaceOrientation" + direction not in orientations:
        errors.append("iPad orientation " + direction)
if config.get("FirebaseMessagingAutoInitEnabled") is not False:
    errors.append("Firebase Messaging automatic registration must be off for Personal Team")
if "remote-notification" in config.get("UIBackgroundModes", []):
    errors.append("unexpected remote-notification background mode")
url = urlparse(config.get("PAWLY_BACKEND_URL", ""))
if url.scheme != "https" or not url.hostname:
    errors.append("PAWLY_BACKEND_URL (HTTPS)")
schemes = [value for item in config.get("CFBundleURLTypes", []) for value in item.get("CFBundleURLSchemes", [])]
if not any(value and "$(" not in value for value in schemes):
    errors.append("GOOGLE_REVERSED_CLIENT_ID")
for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
    primary = config.get(key, {}).get("CFBundlePrimaryIcon", {})
    if primary.get("CFBundleIconName") != "AppIcon" or not primary.get("CFBundleIconFiles"):
        errors.append(key + " (AppIcon)")
if not (bundle / "Assets.car").is_file():
    errors.append("compiled asset catalog")
for language in ["ca", "de", "en", "es", "eu", "fr", "pt"]:
    folder = bundle / f"{language}.lproj"
    if not (folder / "Localizable.strings").is_file() or not (folder / "InfoPlist.strings").is_file():
        errors.append(language)
for scope in ("", "Firebase_FirebaseAuth.bundle", "Firebase_FirebaseFirestore.bundle", "Firebase_FirebaseMessaging.bundle", "GoogleSignIn_GoogleSignIn.bundle"):
    matches = [bundle / "PrivacyInfo.xcprivacy"] if not scope else list(bundle.rglob(scope + "/PrivacyInfo.xcprivacy"))
    if not matches or not matches[0].is_file():
        errors.append("privacy manifest " + (scope or "Pawly"))
    else:
        with matches[0].open("rb") as file:
            plistlib.load(file)
if errors:
    raise SystemExit("Missing or invalid app settings: " + ", ".join(errors))
print("Processed Google, backend, media provider, permission and localization settings passed.")
