"""Run one scheduled Pawly backup or quota check. Installation is always explicit."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
from urllib.parse import urlencode
from urllib.request import Request, urlopen
from zoneinfo import ZoneInfo

from firestore_snapshot import Firestore, export

QUOTAS = {"reads":50000,"writes":20000,"deletes":20000,"worker_requests":100000}

def request(url, token, body=None):
    data = None if body is None else json.dumps(body).encode()
    headers = {"Authorization":"Bearer "+token,"Content-Type":"application/json"}
    if url.startswith("https://monitoring.googleapis.com/v3/projects/"):
        headers["x-goog-user-project"] = url.split("/projects/",1)[1].split("/",1)[0]
    req = Request(url,data=data,headers=headers)
    with urlopen(req,timeout=30) as result:
        return json.load(result)

def utc(value):
    return value.astimezone(timezone.utc).isoformat(timespec="seconds").replace("+00:00","Z")

def usage(project, account, google_token, cloudflare_token, now, fetch=request):
    local = now.astimezone(ZoneInfo("America/Los_Angeles"))
    start = local.replace(hour=0,minute=0,second=0,microsecond=0)
    end = utc(now)
    totals = {}
    for operation in ("read","write","delete"):
        params = {"filter":f'metric.type="firestore.googleapis.com/document/{operation}_ops_count" AND resource.type="firestore.googleapis.com/Database"',
                  "interval.startTime":utc(start),"interval.endTime":end,"view":"FULL","pageSize":1000}
        total = 0
        while True:
            page = fetch("https://monitoring.googleapis.com/v3/projects/"+project+"/timeSeries?"+urlencode(params),google_token)
            if page.get("unreachable") or page.get("executionErrors"):
                raise RuntimeError("Incomplete Firestore metrics")
            for series in page.get("timeSeries",[]):
                total += sum(int(point["value"]["int64Value"]) for point in series["points"])
            token = page.get("nextPageToken")
            if not token:
                break
            params["pageToken"] = token
        totals[operation+"s"] = total
    query = """query Usage($account: string!, $start: Time!, $end: Time!) {
      viewer { accounts(filter: {accountTag: $account}) {
        workersInvocationsAdaptive(limit:1,filter:{datetime_geq:$start,datetime_lt:$end}) { sum { requests } }
      } }
    }"""
    midnight = now.astimezone(timezone.utc).replace(hour=0,minute=0,second=0,microsecond=0)
    result = fetch("https://api.cloudflare.com/client/v4/graphql",cloudflare_token,
                   {"query":query,"variables":{"account":account,"start":utc(midnight),"end":end}})
    if result.get("errors") or len(result.get("data",{}).get("viewer",{}).get("accounts",[])) != 1:
        raise RuntimeError("Unavailable Cloudflare metrics")
    groups = result["data"]["viewer"]["accounts"][0]["workersInvocationsAdaptive"]
    totals["worker_requests"] = sum(row["sum"]["requests"] for row in groups)
    return totals

def warnings(totals):
    return [f"{key} {totals[key]}/{limit}" for key,limit in QUOTAS.items() if totals[key]>=limit*0.8]

def notify(message):
    print(message,flush=True)
    if sys.platform=="darwin":
        subprocess.run(["osascript","-e",'on run argv\n display notification (item 1 of argv) with title "Pawly"\nend run',message],
                       check=False,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)

def backup(project, directory, now):
    folder = Path(directory).expanduser().resolve() / project
    folder.mkdir(mode=0o700,parents=True,exist_ok=True)
    path = folder / ("pawly-"+now.strftime("%Y%m%dT%H%M%SZ")+".sqlite")
    count = export(Firestore(project,max_requests=12000),path,8000)
    print(f"Snapshot verified: {count} documents",flush=True)
    files = sorted(p for p in folder.iterdir() if re.fullmatch(r"pawly-[0-9]{8}T[0-9]{6}Z\.sqlite",p.name))
    for stale in files[:-7]:
        stale.unlink()

def make_agents(project,account,directory,output,gcloud):
    # Generate only. The operator decides whether and when to load these jobs.
    if not shutil.which(gcloud):
        raise ValueError("Install the Google Cloud CLI before preparing the schedule")
    output = Path(output).expanduser().resolve()
    output.mkdir(parents=True,mode=0o700,exist_ok=True)
    directory = Path(directory).expanduser().resolve()
    directory.mkdir(parents=True,mode=0o700,exist_ok=True)
    for action,schedule in [("backup",{"StartCalendarInterval":{"Hour":3,"Minute":15}}),("usage",{"StartInterval":3600,"RunAtLoad":True})]:
        label = "app.pawly."+project+"."+action
        args = [sys.executable,"-B",str(Path(__file__).resolve()),action,"--project",project,"--directory",str(directory)]
        if action=="usage":
            args += ["--account",account]
        data = {"Label":label,"ProgramArguments":args,**schedule,
                "EnvironmentVariables":{"PATH":str(Path(shutil.which(gcloud)).parent)+":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"},
                "StandardOutPath":str(directory/(label+".log")),"StandardErrorPath":str(directory/(label+".log"))}
        path=output/(label+".plist")
        path.write_bytes(plistlib.dumps(data))
        print(path)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=["backup","usage","prepare-schedule"])
    parser.add_argument("--project",required=True)
    parser.add_argument("--account")
    parser.add_argument("--directory",default="~/Library/Application Support/Pawly/Backups")
    parser.add_argument("--output",default="~/Library/Application Support/Pawly/LaunchAgents")
    args=parser.parse_args()
    if not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]",args.project):
        parser.error("Invalid Firebase project ID")
    if args.action!="backup" and not re.fullmatch(r"[0-9a-f]{32}",args.account or ""):
        parser.error("Specify the Cloudflare account ID")
    now=datetime.now(timezone.utc)
    if args.action=="prepare-schedule":
        make_agents(args.project,args.account,args.directory,args.output,"gcloud")
    elif args.action=="backup":
        backup(args.project,args.directory,now)
    else:
        google=subprocess.check_output(["gcloud","auth","application-default","print-access-token"],text=True).strip()
        cloud=subprocess.check_output(["security","find-generic-password","-s","Pawly-Cloudflare-Analytics","-w"],text=True).strip()
        totals=usage(args.project,args.account,google,cloud,now)
        print(now.isoformat(),json.dumps(totals),flush=True)
        for warning in warnings(totals):
            notify("Uso diario superior al umbral del 80 %: "+warning)

if __name__=="__main__":
    try:
        main()
    except Exception as error:
        notify("No se pudo completar la tarea de Pawly. Revisa las credenciales, las cuotas y el registro local.")
        raise SystemExit(type(error).__name__+": "+str(error))
