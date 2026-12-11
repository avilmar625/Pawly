"""Export typed Firestore documents to a private, versioned SQLite file on the operator's disk."""
import argparse
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import tempfile
from urllib.error import HTTPError
from urllib.parse import quote, urlencode
from urllib.request import Request, urlopen

PRODUCTION = "pawly-83dca"

def canonical(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False)

def segments(path):
    parts = path.split("/")
    if len(parts) % 2 or any(part in ("", ".", "..") for part in parts):
        raise ValueError("Invalid document path")
    return parts

class Firestore:
    def __init__(self, project, emulator=False, max_requests=20000):
        if not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", project):
            raise ValueError("Invalid project ID")
        self.project = project
        self.emulator = emulator
        self.root = "projects/" + project + "/databases/(default)/documents"
        self.remaining = max_requests
        self.token = "owner"
        if emulator:
            address = os.environ.get("FIRESTORE_EMULATOR_HOST", "127.0.0.1:8080")
            if not project.startswith("demo-") or not re.fullmatch(r"(127\.0\.0\.1|localhost):[0-9]+", address):
                raise ValueError("Use a demo project and a loopback emulator")
            self.base = "http://" + address + "/v1/" + self.root
        else:
            if project.startswith("demo-") or os.environ.get("FIRESTORE_EMULATOR_HOST"):
                raise ValueError("Use --emulator for local data")
            self.base = "https://firestore.googleapis.com/v1/" + self.root
            self.token = subprocess.check_output(["gcloud","auth","application-default","print-access-token"],text=True).strip()

    def call(self, suffix, data=None, missing_ok=False):
        if self.remaining <= 0:
            raise RuntimeError("Request budget reached; the operation can be retried")
        self.remaining -= 1
        req = Request(self.base + suffix, data=None if data is None else canonical(data).encode(),
                      headers={"Authorization":"Bearer "+self.token, "Content-Type":"application/json",
                               **({} if self.emulator else {"x-goog-user-project":self.project})})
        try:
            with urlopen(req, timeout=45) as response:
                return json.load(response)
        except HTTPError as error:
            if missing_ok and error.code == 404:
                return None
            raise RuntimeError("Firestore returned HTTP " + str(error.code)) from None

    def snapshot_time(self):
        rows = self.call(":batchGet", {"documents":[self.root+"/snapshotProbe/current"],"mask":{"fieldPaths":["__name__"]}})
        return rows[0]["readTime"]

    def documents(self, read_time):
        def walk(parent):
            encoded = quote(parent, safe="/")
            prefix = "/" + encoded if parent else ""
            page = ""
            while True:
                result = self.call(prefix+":listCollectionIds", {"pageSize":100, "pageToken":page, "readTime":read_time})
                for collection in result.get("collectionIds", []):
                    token = ""
                    while True:
                        # The emulator HTTP gateway expects protobuf subfields for Timestamp query parameters.
                        timestamp = {"readTime":read_time}
                        if self.emulator:
                            instant = datetime.fromisoformat(read_time.replace("Z","+00:00"))
                            timestamp = {"readTime.seconds":int(instant.timestamp()),"readTime.nanos":instant.microsecond*1000}
                        params = urlencode({**timestamp, "pageSize":100, "showMissing":"true","pageToken":token})
                        batch = self.call(prefix + "/" + quote(collection,safe="") + "?" + params)
                        for doc in batch.get("documents", []):
                            path = doc["name"][len(self.root)+1:]
                            if not doc["name"].startswith(self.root+"/"):
                                raise ValueError("Unexpected document origin")
                            segments(path)
                            if "createTime" in doc:
                                yield path, doc.get("fields", {})
                            yield from walk(path)
                        token = batch.get("nextPageToken")
                        if not token:
                            break
                page = result.get("nextPageToken")
                if not page:
                    break
        yield from walk("")

def digest(db, header):
    result = hashlib.sha256((canonical(header)+"\n").encode())
    for path, body in db.execute("SELECT path, body FROM docs ORDER BY path"):
        segments(path)
        fields = json.loads(body)
        if not isinstance(fields,dict):
            raise ValueError("Invalid fields")
        result.update((canonical([path, fields])+"\n").encode())
    return result.hexdigest()

def export(client, output, max_documents):
    output = Path(output).expanduser().resolve()
    if output.exists():
        raise FileExistsError("Choose a new backup file")
    output.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    fd, temp = tempfile.mkstemp(prefix=".pawly-snapshot-",dir=output.parent)
    os.close(fd)
    try:
        db = sqlite3.connect(temp)
        try:
            db.executescript("CREATE TABLE docs(path TEXT PRIMARY KEY, body TEXT NOT NULL); CREATE TABLE manifest(value TEXT NOT NULL);")
            read_time = client.snapshot_time()
            count = 0
            for path, fields in client.documents(read_time):
                count += 1
                if count > max_documents:
                    raise RuntimeError("Document budget reached")
                db.execute("INSERT INTO docs VALUES (?,?)",(path,canonical(fields)))
            header = {"version":1,"project":client.project,"readTime":read_time,"documents":count}
            db.execute("INSERT INTO manifest VALUES (?)",(canonical({**header,"sha256":digest(db,header)}),))
            db.commit()
        finally:
            db.close()
        os.link(temp,output)  # Atomic, and refuses to replace an existing backup.
        return count
    finally:
        Path(temp).unlink(missing_ok=True)

def remap(fields, old, new):
    def transform(value):
        if "referenceValue" in value and value["referenceValue"].startswith(old+"/"):
            return {"referenceValue":new+value["referenceValue"][len(old):]}
        if "mapValue" in value and "fields" in value["mapValue"]:
            return {"mapValue":{"fields":remap(value["mapValue"]["fields"],old,new)}}
        if "arrayValue" in value and "values" in value["arrayValue"]:
            return {"arrayValue":{"values":[transform(item) for item in value["arrayValue"]["values"]]}}
        return value
    return {key:transform(value) for key,value in fields.items()}

def restore(client, archive):
    if client.project == PRODUCTION:
        raise ValueError("Restore is restricted to staging or the emulator")
    db = sqlite3.connect(Path(archive).resolve().as_uri()+"?mode=ro",uri=True)
    try:
        db.execute("PRAGMA trusted_schema=OFF")
        header, = db.execute("SELECT value FROM manifest").fetchone()
        header = json.loads(header)
        checksum = header.pop("sha256")
        count = db.execute("SELECT COUNT(*) FROM docs").fetchone()[0]
        if header["version"] != 1 or count != header["documents"] or checksum != digest(db,header):
            raise ValueError("Snapshot integrity check failed")
        if header["project"] == client.project:
            raise ValueError("Restore to a separate project")
        old = "projects/"+header["project"]+"/databases/(default)/documents"
        def check_target():
            total = 0
            for path, fields in client.documents(client.snapshot_time()):
                row = db.execute("SELECT body FROM docs WHERE path=?",(path,)).fetchone()
                if not row or remap(json.loads(row[0]),old,client.root) != fields:
                    raise ValueError("Target contains unrelated or modified data; choose a fresh staging project")
                total += 1
            return total
        check_target()
        for path, body in db.execute("SELECT path,body FROM docs ORDER BY path"):
            fields = remap(json.loads(body),old,client.root)
            doc = client.call("/"+quote(path,safe="/"),missing_ok=True)
            if doc is None:
                client.call(":commit",{"writes":[{"update":{"name":client.root+"/"+path,"fields":fields},
                                                  "currentDocument":{"exists":False}}]})
            elif doc.get("fields",{}) != fields:
                raise ValueError("Target changed during restore")
        if check_target() != count:
            raise ValueError("Restored count differs from the snapshot")
        return count
    finally:
        db.close()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=["export","restore"])
    parser.add_argument("archive")
    parser.add_argument("--project",required=True)
    parser.add_argument("--emulator",action="store_true")
    parser.add_argument("--max-documents",type=int,default=8000)
    parser.add_argument("--max-requests",type=int,default=20000)
    args = parser.parse_args()
    client = Firestore(args.project,args.emulator,args.max_requests)
    count = export(client,args.archive,args.max_documents) if args.action=="export" else restore(client,args.archive)
    print(f"{args.action}: {count} documents verified")

if __name__ == "__main__":
    main()
