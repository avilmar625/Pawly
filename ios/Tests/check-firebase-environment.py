"""Validate the specific Firebase file that Xcode packaged, without logging its contents."""
import os
import plistlib
from pathlib import Path
from urllib.parse import urlparse

def validate(settings):
    release = settings["CONFIGURATION"] in ("Release", "Distribution")
    bundle = Path(settings["TARGET_BUILD_DIR"]) / settings["UNLOCALIZED_RESOURCES_FOLDER_PATH"]
    development, production = bundle / "FirebaseDevelopment.plist", bundle / "GoogleService-Info.plist"
    expected, forbidden = (production, development) if release else (development, production)
    if forbidden.exists():
        raise ValueError("Bundle contains Firebase configuration for another environment")
    if not expected.exists():
        if release and settings.get("PLATFORM_NAME") == "iphoneos":
            raise ValueError("Distribution or Release requires the production GoogleService-Info.plist")
        return
    with expected.open("rb") as file:
        data = plistlib.load(file)
    project = settings.get("PAWLY_FIREBASE_PROJECT_ID", "")
    if not project or data.get("PROJECT_ID") != project or (project == "pawly-83dca") != release:
        raise ValueError("Unexpected Firebase project for this configuration")
    if data.get("BUNDLE_ID") != settings["PRODUCT_BUNDLE_IDENTIFIER"]:
        raise ValueError("Wrong Firebase bundle ID")
    # Email-only staging is valid before Google OAuth has been enabled.
    client = data.get("CLIENT_ID") or ""
    if client != settings.get("GOOGLE_CLIENT_ID", "") or (release and not client):
        raise ValueError("Google sign-in client and Firebase app must belong to the same environment")
    origin = urlparse(settings.get("PAWLY_BACKEND_URL",""))
    host = "pawly-api" if release else "pawly-api-staging"
    if origin.scheme != "https" or origin.netloc != host + ".alexvilarrubla619.workers.dev" or origin.path.strip("/") or origin.query or origin.fragment:
        raise ValueError("Wrong Worker origin for this configuration")

if __name__ == "__main__":
    validate(os.environ)
