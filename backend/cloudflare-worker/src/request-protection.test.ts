import {beforeAll,describe,expect,it,vi} from "vitest";
import {createLocalJWKSet,exportJWK,generateKeyPair,SignJWT,type KeyLike} from "jose";
import {protectRequest,verifyAppCheck} from "./request-protection";
import worker from "./index";

const number="123456", app="1:123456:ios:deadbeef";
const env={FIREBASE_PROJECT_NUMBER:number,APP_CHECK_APP_IDS:app,APP_CHECK_MODE:"enforce"};
let key:KeyLike, getKey:ReturnType<typeof createLocalJWKSet>;
beforeAll(async()=>{
  const keys=await generateKeyPair("RS256");key=keys.privateKey;
  getKey=createLocalJWKSet({keys:[{...await exportJWK(keys.publicKey),alg:"RS256",kid:"test"}]});
});
const jwt=(subject=app,aud="projects/"+number,iss="https://firebaseappcheck.googleapis.com/"+number,expire="5m",typ="JWT",signer=key)=>
  new SignJWT({}).setProtectedHeader({alg:"RS256",kid:"test",typ}).setIssuer(iss).setAudience(aud).setSubject(subject).setIssuedAt().setExpirationTime(expire).sign(signer);
const request=(path:string,proof="proof")=>new Request("https://pawly.test"+path,{method:"POST",
  headers:{"X-Firebase-AppCheck":proof,authorization:"Bearer identity-token"}});
describe("Worker request protection",()=>{
 it("binds the signature, project, expiry, type and registered app",async()=>{
   await expect(verifyAppCheck(await jwt(),env,getKey)).resolves.toBeUndefined();
   for(const token of [await jwt("another-app"),await jwt(app,"projects/staging"),await jwt(app,undefined,"another-issuer"),
     await jwt(app,undefined,undefined,"-1s"),await jwt(app,undefined,undefined,undefined,"other"),
     await jwt(app,undefined,undefined,undefined,undefined,(await generateKeyPair("RS256")).privateKey)]) {
     await expect(verifyAppCheck(token,env,getKey)).rejects.toThrow();
   }
 });
 it("enforces attestation before consuming quotas and before any data access",async()=>{
   const user=vi.fn();
   expect((await protectRequest(request("/v1/phone/verify",""),env,user))?.status).toBe(401);
   expect((await worker.fetch(request("/v1/cloudinary/assets/delete",""),{...env,FIREBASE_PROJECT_ID:"demo",FIREBASE_CLIENT_EMAIL:"",FIREBASE_PRIVATE_KEY:""})).status).toBe(401);
   expect(user).not.toHaveBeenCalled();
   expect(await protectRequest(request("/v1/phone/verify",""),{...env,APP_CHECK_MODE:"monitor"},user)).toBeUndefined();
 });
 it("reports an empty enforcement allowlist as a configuration failure",async()=>{
   const log=vi.spyOn(console,"error").mockImplementation(()=>{});
   const attest=vi.fn(), user=vi.fn();
   try {
     for(const ids of [undefined,""," , "]) {
       const result=await protectRequest(request("/v1/phone/verify"),{...env,APP_CHECK_APP_IDS:ids},user,attest);
       expect(result?.status).toBe(503);
       expect(await result?.text()).toContain("APP_CHECK_APP_IDS");
     }
     expect(log).toHaveBeenCalledWith(JSON.stringify({event:"app_check_config",field:"APP_CHECK_APP_IDS",mode:"enforce"}));
     expect(attest).not.toHaveBeenCalled();
     expect(user).not.toHaveBeenCalled();
   } finally { log.mockRestore(); }
 });
 it("charges each protected route to the authenticated UID and shares limits within a category",async()=>{
   const accept=async()=>{};
   for(const [binding,paths] of Object.entries({UPLOAD_LIMIT:["/v1/media/upload/post-photos","/v1/media/upload/pet-videos"],
      SEARCH_LIMIT:["/v1/events/attendees","/v1/me/relationships","/v1/phone/discovery/matches"],
      PUSH_LIMIT:["/v1/activity-notifications","/v1/lost-pet-alerts"]})){
     const limit=vi.fn().mockResolvedValueOnce({success:true}).mockResolvedValue({success:false});
     for(const [i,path] of paths.entries()){
       const result=await protectRequest(request(path),{...env,[binding]:{limit}},async()=>"firebase-uid",accept);
       expect(result?.status).toBe(i===0?undefined:429);
       if(i) expect(result?.headers.get("retry-after")).toBe("60");
       expect(limit).toHaveBeenLastCalledWith({key:"firebase-uid"});
     }
   }
 });
 it("rejects invalid identities, unavailable limiters and unknown configuration",async()=>{
   const accept=async()=>{}, r=request("/v1/activity-notifications");
   expect((await protectRequest(r,env,async()=>{throw Error()},accept))?.status).toBe(401);
   expect((await protectRequest(r,env,async()=>"uid",accept))?.status).toBe(503);
   expect((await protectRequest(r,{...env,APP_CHECK_MODE:"typo"},async()=>"uid",accept))?.status).toBe(503);
 });
});
