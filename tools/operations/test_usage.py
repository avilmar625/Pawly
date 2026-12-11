from datetime import datetime, timezone
from pathlib import Path
import plistlib
import tempfile
import unittest
from urllib.parse import parse_qs, urlparse
from unittest.mock import patch

from operations import make_agents, usage, warnings

class UsageTests(unittest.TestCase):
    def test_calendar_boundaries_pagination_and_threshold(self):
        queries=[]
        def fetch(url, token, body=None):
            if body is not None:
                self.assertEqual(body["variables"]["start"],"2026-07-12T00:00:00Z")
                return {"data":{"viewer":{"accounts":[{"workersInvocationsAdaptive":[{"sum":{"requests":79999}}]}]}}}
            q=parse_qs(urlparse(url).query)
            self.assertEqual(q["interval.startTime"],["2026-07-12T07:00:00Z"])
            queries.append(q["filter"])
            if "/read_ops_count" in q["filter"][0]:
                if "pageToken" not in q:
                    return {"timeSeries":[{"points":[{"value":{"int64Value":"39999"}}]}],"nextPageToken":"two"}
                return {"timeSeries":[{"points":[{"value":{"int64Value":"1"}}]}]}
            return {}
        totals=usage("demo-pawly","account","fixture","fixture",datetime(2026,7,12,15,tzinfo=timezone.utc),fetch)
        self.assertEqual(warnings(totals),["reads 40000/50000"])
        self.assertEqual(len(queries),4)

    def test_unknown_analytics_is_not_reported_as_zero(self):
        with self.assertRaises(RuntimeError):
            usage("demo-pawly","account","fixture","fixture",datetime.now(timezone.utc),
                  lambda url,token,body=None: {"errors":[{}]} if body else {})

    def test_prepare_only_writes_two_local_descriptions(self):
        with tempfile.TemporaryDirectory() as temp, patch("operations.shutil.which",return_value="/test/bin/gcloud"):
            make_agents("demo-pawly","a"*32,Path(temp)/"backups",Path(temp)/"agents","gcloud")
            jobs=[plistlib.loads(p.read_bytes()) for p in (Path(temp)/"agents").glob("*.plist")]
            self.assertEqual(len(jobs),2)
            self.assertTrue(any(j.get("StartCalendarInterval")=={"Hour":3,"Minute":15} for j in jobs))
            self.assertTrue(any(j.get("StartInterval")==3600 for j in jobs))
            self.assertTrue(all(j["ProgramArguments"][1]=="-B" for j in jobs))

if __name__=="__main__":
    unittest.main()
