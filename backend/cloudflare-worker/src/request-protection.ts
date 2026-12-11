import { createRemoteJWKSet, jwtVerify, type JWTVerifyGetKey } from "jose";
import { parseBearerToken } from "./privacy-utils";

interface LimitBinding { limit(input: {key: string}): Promise<{success: boolean}> }
export interface RequestProtection {
  FIREBASE_PROJECT_NUMBER?: string;
  APP_CHECK_MODE?: string;
  APP_CHECK_APP_IDS?: string;
  UPLOAD_LIMIT?: LimitBinding;
  SEARCH_LIMIT?: LimitBinding;
  PUSH_LIMIT?: LimitBinding;
}

const keys = createRemoteJWKSet(new URL("https://firebaseappcheck.googleapis.com/v1/jwks"), {cacheMaxAge: 6*3600_000});
export async function verifyAppCheck(token: string, env: RequestProtection, getKey: JWTVerifyGetKey = keys) {
  const number = env.FIREBASE_PROJECT_NUMBER;
  if (!number || !/^\d+$/.test(number)) throw Error("Missing Firebase project number");
  const {payload, protectedHeader} = await jwtVerify(token, getKey, {
    algorithms: ["RS256"], issuer: "https://firebaseappcheck.googleapis.com/"+number,
    audience: "projects/"+number, requiredClaims: ["sub","exp","iat"]
  });
  const allowed = (env.APP_CHECK_APP_IDS ?? "").split(",").map(id => id.trim()).filter(Boolean);
  if (protectedHeader.typ !== "JWT" || !payload.sub || !allowed.includes(payload.sub)) throw Error("Unregistered app");
}

function quota(path: string): "UPLOAD_LIMIT" | "SEARCH_LIMIT" | "PUSH_LIMIT" | undefined {
  if (path.startsWith("/v1/media/upload/")) return "UPLOAD_LIMIT";
  if (["/v1/events/attendees","/v1/me/relationships","/v1/phone/discovery/matches"].includes(path)) return "SEARCH_LIMIT";
  if (["/v1/activity-notifications","/v1/lost-pet-alerts"].includes(path)) return "PUSH_LIMIT";
}

export async function protectRequest(request: Request, env: RequestProtection, user: (token: string) => Promise<string>,
                                     attest = verifyAppCheck): Promise<Response | undefined> {
  const error = (status: number, message: string, headers?: Record<string,string>) =>
    Response.json({error:message}, {status,headers:{"cache-control":"no-store",...headers}});
  const path = new URL(request.url).pathname;
  if (request.method !== "POST" || !path.startsWith("/v1/")) return;
  if (env.APP_CHECK_MODE !== "monitor" && env.APP_CHECK_MODE !== "enforce") return error(503,"App Check configuration missing");
  if (env.APP_CHECK_MODE === "enforce" && !env.APP_CHECK_APP_IDS?.split(",").some(id => id.trim())) {
    console.error(JSON.stringify({event:"app_check_config",field:"APP_CHECK_APP_IDS",mode:"enforce"}));
    return error(503,"App Check configuration missing: APP_CHECK_APP_IDS");
  }
  const proof = request.headers.get("X-Firebase-AppCheck");
  let valid = false;
  if (proof) {
    try { await attest(proof, env); valid = true; } catch { /* No request identifiers in metrics. */ }
  }
  if (valid && env.APP_CHECK_MODE === "monitor") {
    console.info(JSON.stringify({event:"app_check",mode:"monitor",result:"verified"}));
  }
  if (!valid) {
    console.warn(JSON.stringify({event:"app_check",mode:env.APP_CHECK_MODE,result:proof ? "invalid" : "missing"}));
    if (env.APP_CHECK_MODE === "enforce") return error(401,"App verification required");
  }
  const bucket = quota(path);
  if (!bucket) return;
  const bearer = parseBearerToken(request.headers.get("authorization"));
  if (!bearer) return error(401,"Authentication required");
  let uid: string;
  try { uid = await user(bearer); } catch { return error(401,"Authentication required"); }
  try {
    const binding = env[bucket];
    if (!binding) return error(503,"Quota unavailable");
    if (!(await binding.limit({key:uid})).success) return error(429,"Rate limit reached",{"retry-after":"60"});
  } catch { return error(503,"Quota unavailable"); }
}
