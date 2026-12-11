"""Check the mobile transports for every POST route registered by the Worker."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[3]
worker = (root / "backend/cloudflare-worker/src/index.ts").read_text()
routes = set(re.findall(r'request\.method === "POST" && url\.pathname(?: === |\.startsWith\()"(/v1/[^"]+)"', worker))
ios = root / "ios/Pawly"
android = root / "app/src/main/java/com/pawly/app"
sources = {"iOS": list(ios.rglob("*.swift")), "Android": list(android.rglob("*.kt"))}
texts = {os: {p.name: p.read_text() for p in paths} for os, paths in sources.items()}
# A direct transport builds its own request. Other routes must call the common JSON transport.
direct = {"/v1/activity-notifications", "/v1/media/upload/"}
absent = {"iOS": {"/v1/phone/verify"}, "Android": {"/v1/me/relationships"}}
for os, files in texts.items():
    expected = routes - absent[os] - direct
    source = "\n".join(files.values())
    pattern = r'postJSON\(\s*path:\s*"(/v1/[^"]+)"' if os == "iOS" else r'postBackend\(\s*"(/v1/[^"]+)"'
    generic = set(re.findall(pattern, source))
    assert generic == expected, (os, generic ^ expected)
    for route in expected:
        # Catch a second caller using this route without the authenticated transport.
        assert source.count('"'+route+'"') == re.findall(pattern, source).count(route), (os, route)
    for route in absent[os]:
        assert route not in source, (os, route, "previously unused route now has a caller")

def ordered(source, *tokens):
    for token in tokens:
        start = source.find(token)
        assert start >= 0, token
        source = source[start + len(token):]

swift = texts["iOS"]
attach = "try await PawlyAppCheck.attach(to: &request)"
ordered(swift["PawlyAppCheck.swift"], "token(forcingRefresh: false)", 'forHTTPHeaderField: "X-Firebase-AppCheck"')
ordered(swift["PawlyBackendClient.swift"], "func postJSON(", attach, ".data(for: request)")
ordered(swift["PawlyPushDispatcher.swift"], '"/v1/activity-notifications"', attach, ".data(for: request)")
ordered(swift["PawlyUploadContract.swift"], 'appendingPathComponent("v1/media/upload")')
ordered(swift["PawlyCloudinaryUploader.swift"], "contract.request(", attach, "await send(request)")
kotlin = texts["Android"]
header = '.header("X-Firebase-AppCheck", FirebaseAppCheck.getInstance().getAppCheckToken(false).await().token)'
repo = kotlin["FirebaseCommunityRepository.kt"]
ordered(repo.split("private suspend fun postBackend(")[1], ".url(baseUrl + path)", header, ".post(", ".newCall(request)")
ordered(repo.split("private suspend fun dispatchActivityPush(")[1].split("private suspend fun")[0],
        "/v1/activity-notifications", header, ".post(", ".newCall(request)")
ordered(kotlin["CloudinaryImageUploader.kt"], "/v1/media/upload/", header, ".post(", ".newCall(request)")
assert direct <= routes
for route in sorted(routes):
    print(route, ", ".join(os for os in texts if route not in absent[os]))
