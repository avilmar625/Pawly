import io
import json
import plistlib
import tempfile
import unittest
from unittest.mock import patch
from contextlib import redirect_stdout
from pathlib import Path
import doctor


class StagingChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.plist = self.root / "ios/Pawly/FirebaseDevelopment.plist"
        self.plist.parent.mkdir(parents=True)
        self.data = {"PROJECT_ID": doctor.PROJECT, "BUNDLE_ID": doctor.BUNDLE, "CLIENT_ID": "fixture.apps.example",
                     "REVERSED_CLIENT_ID": "example.apps.fixture", "GOOGLE_APP_ID": "test", "GCM_SENDER_ID": "123"}
        self.plist.write_bytes(plistlib.dumps(self.data))
        self.config = self.root / "ios/Config.staging.local.xcconfig"
        self.config.write_text(f"""PAWLY_FIREBASE_PROJECT_ID = {doctor.PROJECT}
GOOGLE_CLIENT_ID = fixture.apps.example
GOOGLE_REVERSED_CLIENT_ID = example.apps.fixture
CLOUDINARY_CLOUD_NAME = fixture
PAWLY_BACKEND_URL = {doctor.ORIGIN.replace('//','/$()/')}
""")
        (self.root / "firestore.rules").write_text("fixture")
        self.toml = self.root / "backend/cloudflare-worker/wrangler.toml"
        self.toml.parent.mkdir(parents=True)
        self.toml.write_text(f"""[env.staging]
name = "pawly-api-staging"
[env.staging.vars]
FIREBASE_PROJECT_ID = "{doctor.PROJECT}"
FIREBASE_PROJECT_NUMBER = "123"
APP_CHECK_APP_IDS = "test"
APP_CHECK_MODE = "monitor"
[env.production.vars]
APP_CHECK_MODE = "enforce"
""")

    def check(self, rules=lambda: "same", ping=lambda: True, media=lambda root: True):
        output = io.StringIO()
        with redirect_stdout(output):
            result = doctor.inspect(self.root, ping, rules, media)
        self.assertNotIn("fixture", output.getvalue() + str(result))
        return [label for label, good in result if not good]

    def test_valid(self):
        self.assertEqual(self.check(), [])

    def test_missing_and_malformed(self):
        self.plist.unlink()
        self.assertGreater(len(self.check()), 3)
        self.plist.write_bytes(b"bad")
        self.assertTrue(self.check())

    def test_wrong_project_and_worker_do_not_connect(self):
        self.data.update(PROJECT_ID="pawly-83dca", BUNDLE_ID="com.alexvilarrubla.pawly")
        self.plist.write_bytes(plistlib.dumps(self.data))
        self.config.write_text(self.config.read_text().replace("-staging.", "."))
        self.assertGreaterEqual(len(self.check(self.fail, self.fail, self.fail)), 4)

    def test_wrong_worker_does_not_query_cloudflare(self):
        self.toml.write_text(self.toml.read_text().replace("pawly-api-staging", "pawly-api"))
        self.assertIn("Wrangler", self.check(media=self.fail)[0])

    def test_cloudinary_requires_every_secret_and_only_queries_staging(self):
        with patch("doctor.subprocess.run") as run:
            run.return_value.returncode = 0
            keys = ["CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET", "CLOUDINARY_CLOUD_NAME"]
            for missing in [None, *keys]:
                run.return_value.stdout = json.dumps([{"name": key} for key in keys if key != missing])
                self.assertEqual(len(self.check(media=doctor.media_bindings)), int(missing is not None))
            args = run.call_args.args[0]
            self.assertEqual(args[1:3], ["secret", "list"])
            self.assertEqual(args[args.index("--env") + 1], "staging")
            self.assertNotIn("--name", args)

    def test_cloudflare_offline_does_not_report_absence_or_leak_output(self):
        with patch("doctor.subprocess.run") as run:
            run.return_value.returncode = 1
            run.return_value.stdout = "fixture"
            self.assertIn("Wrangler", self.check(media=doctor.media_bindings)[0])
            run.side_effect = FileNotFoundError()
            self.assertIn("Wrangler", self.check(media=doctor.media_bindings)[0])

    def test_staging_kv_needs_live_binding_but_no_cloudinary(self):
        self.config.write_text(self.config.read_text().replace("CLOUDINARY_CLOUD_NAME = fixture", ""))
        self.toml.write_text(self.toml.read_text() +
                             '\n[[env.staging.kv_namespaces]]\nbinding = "STAGING_MEDIA"\nid = "fixture"\n')
        self.assertEqual(self.check(ping=lambda: "staging-kv", media=self.fail), [])
        self.assertIn("Cloudflare KV", self.check(media=self.fail)[0])

    def test_google_and_reverse_must_agree(self):
        self.data.update(CLIENT_ID="wrong", REVERSED_CLIENT_ID="wrong")
        self.plist.write_bytes(plistlib.dumps(self.data))
        self.assertEqual(len(self.check()), 2)

    def test_offline_missing_different_and_unknown_rules(self):
        for state in ("missing", "different", None):
            self.assertEqual(len(self.check(lambda: state, lambda: False)), 2)

    def test_unknown_app_check_mode(self):
        self.toml.write_text(self.toml.read_text().replace("monitor", "fixture"))
        self.assertEqual(len(self.check()), 1)


    def test_health_checks_the_service_and_never_redirects(self):
        with patch("doctor.build_opener") as opener:
            response = opener.return_value.open.return_value.__enter__.return_value
            response.status = 200
            response.read.return_value = b'{"service":"pawly-api","status":"ok"}'
            self.assertTrue(doctor.health())
            request = opener.return_value.open.call_args.args[0]
            self.assertEqual(request.full_url, doctor.ORIGIN + "/health")
            self.assertIn("Pawly", request.get_header("User-agent"))
            self.assertIsNone(doctor.NoRedirect().redirect_request())
            response.read.return_value = b'{"status":"ok"}'
            self.assertFalse(doctor.health())
