"""Check generated project metadata in isolation, without building or contacting Firebase."""
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class ReleaseOptions(unittest.TestCase):
    def test_optional_projects(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for path in ("project.yml", "ReleaseOptions/prepare.py", "Pawly/Info.plist",
                         "Pawly/PawlyDistribution.entitlements", "Pawly/Pawly.entitlements"):
                (root / path).parent.mkdir(exist_ok=True)
                shutil.copyfile(ROOT / path, root / path)
            for folder in ("IntegrationTests", "UITests"):
                (root / folder).mkdir()
            for filename in ("Config.Development.xcconfig", "Config.Production.xcconfig"):
                (root / filename).touch()
            normal = plistlib.loads((root / "Pawly/Info.plist").read_bytes())
            self.assertFalse(normal["FirebaseMessagingAutoInitEnabled"])
            self.assertNotIn("remote-notification", normal.get("UIBackgroundModes", []))
            self.assertNotIn("FirebaseCrashlytics", (root / "project.yml").read_text())
            for name in ("Pawly.entitlements", "PawlyDistribution.entitlements"):
                self.assertNotIn("aps-environment", plistlib.loads((root / "Pawly" / name).read_bytes()))
            for apns, crash in [(True, True), (True, False), (False, True)]:
                with self.subTest(apns=apns, crashlytics=crash):
                    self.check_variant(root, apns, crash)

    def check_variant(self, root, apns, crash):
        flags = (["--apns"] if apns else []) + (["--crashlytics"] if crash else [])
        subprocess.run([sys.executable, "ReleaseOptions/prepare.py", *flags], cwd=root, check=True)
        spec = ".pawly-distribution/project.json"
        target = json.loads((root / spec).read_text())["targets"]["Pawly"]
        for name, config in target["settings"]["configs"].items():
            settings = dict(target["settings"]["base"], **config)
            self.assertEqual(name, "Distribution")
            release = True
            info = plistlib.loads((root / settings["INFOPLIST_FILE"]).read_bytes())
            self.assertEqual(info["FirebaseMessagingAutoInitEnabled"], apns)
            self.assertEqual("remote-notification" in info.get("UIBackgroundModes", []), apns)
            self.assertEqual(info.get("FirebaseCrashlyticsCollectionEnabled", False), crash and release)
            ent = plistlib.loads((root / settings["CODE_SIGN_ENTITLEMENTS"]).read_bytes())
            self.assertEqual(ent.get("aps-environment"), "production" if apns and release else None)
            self.assertEqual(bool(ent.get("com.apple.developer.applesignin")), release)
            self.assertEqual(bool(ent.get("com.apple.developer.devicecheck.appattest-environment")), release)
        subprocess.run(["xcodegen", "generate", "--spec", spec, "--project-root", ".", "--project", ".",
                        "--no-env", "--quiet"], check=True, cwd=root)
        project = (root / "PawlyDistribution.xcodeproj/project.pbxproj").read_text()
        self.assertIn("FirebaseMessaging", project)
        self.assertIn("name = Distribution;", project)
        self.assertNotIn("name = Debug;", project)
        self.assertNotIn("name = Release;", project)
        scheme = root / "PawlyDistribution.xcodeproj/xcshareddata/xcschemes/PawlyDistribution.xcscheme"
        self.assertIn('buildConfiguration = "Distribution"', scheme.read_text())
        self.assertEqual(".pawly-distribution/Distribution.entitlements" in project, apns)
        for marker in ("FirebaseCrashlytics", "/Crashlytics/run", "runOnlyForDeploymentPostprocessing = 1"):
            self.assertEqual(marker in project, crash)
        if crash:
            script = target["postBuildScripts"][-1]
            self.assertEqual(len(script["inputFiles"]), 5)
            self.assertTrue(script["runOnlyWhenInstalling"])
            subprocess.run(["sh", "-n"], input=script["script"], text=True, check=True)


if __name__ == "__main__":
    unittest.main()
