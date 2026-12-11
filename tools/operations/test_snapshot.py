import os
from pathlib import Path
import sqlite3
import tempfile
import unittest
from urllib.parse import quote

from firestore_snapshot import Firestore, export, restore

@unittest.skipUnless(os.environ.get("FIRESTORE_EMULATOR_HOST"),"requires local Firestore demo emulator")
class RoundTrip(unittest.TestCase):
    def test_round_trip_and_retry(self):
        source = Firestore("demo-pawly",True)
        target = Firestore("demo-pawly-restore",True)
        path = "snapshotPets/mi gato/visits/one"
        rich = {"visit":{"timestampValue":"2026-01-02T03:04:05Z"},"raw":{"bytesValue":"AQI="},
                "nested":{"mapValue":{"fields":{"ref":{"arrayValue":{"values":[{"referenceValue":source.root+"/"+path}]}}}}},
                "cost":{"integerValue":"9007199254740993"},"coordinate":{"geoPointValue":{"latitude":40,"longitude":2}}}
        source.call(":commit",{"writes":[{"update":{"name":source.root+"/"+path,"fields":rich}},
                                         {"update":{"name":source.root+"/snapshotPets/empty","fields":{}}}]})
        with tempfile.TemporaryDirectory() as directory:
            archive = Path(directory)/"verified.sqlite"
            with self.assertRaises(RuntimeError):
                export(source,archive,1)
            self.assertFalse(archive.exists())
            self.assertEqual(export(source,archive,10),2)
            self.assertEqual(archive.stat().st_mode & 0o777,0o600)
            with self.assertRaises(FileExistsError):
                export(source,archive,10)
            self.assertEqual(restore(target,archive),2)
            self.assertEqual(restore(target,archive),2)
            got = target.call("/"+quote(path))["fields"]
            self.assertEqual(got["cost"]["integerValue"],"9007199254740993")
            self.assertEqual(got["nested"]["mapValue"]["fields"]["ref"]["arrayValue"]["values"][0]["referenceValue"],target.root+"/"+path)
            self.assertIsNone(target.call("/snapshotPets/mi%20gato",missing_ok=True))
            target.call(":commit", {"writes":[{"update":{"name":target.root+"/"+path, "fields":{"new":{"booleanValue":True}}}}]})
            with self.assertRaisesRegex(ValueError,"modified"):
                restore(target,archive)
            with sqlite3.connect(archive) as db:
                db.execute("DELETE FROM docs")
            with self.assertRaisesRegex(ValueError,"integrity"):
                restore(target,archive)

    def test_reject_live_target(self):
        class Live:
            project="pawly-83dca"
        with self.assertRaisesRegex(ValueError,"staging"):
            restore(Live(),Path("unused"))

if __name__=="__main__":
    unittest.main()
