import { describe, expect, it, vi } from "vitest";
import { cloudPrefix, deletionTick, folders, selectors } from "./account-deletion";
const config={FIREBASE_PROJECT_ID:"demo-pawly",CLOUDINARY_CLOUD_NAME:"test",CLOUDINARY_API_KEY:"key",CLOUDINARY_API_SECRET:"secret"};
const name="projects/demo-pawly/databases/(default)/documents/accountDeletionJobs/alex";
function harness(step:number, outcome:object={}, status=200) {
  const calls:{url:string;body:any}[]=[];
  const job={name,updateTime:"v1",fields:{step:{integerValue:String(step)}}};
  const send=vi.fn(async (input:RequestInfo|URL, init?:RequestInit)=>{
    const url=String(input),body=init?.body ? JSON.parse(String(init.body)) : null;
    calls.push({url,body});
    if (url.endsWith(":runQuery") && calls.length===1) return Response.json([{document:job}]);
    if (url.endsWith(":commit")) return Response.json({});
    return Response.json(outcome,{status});
  });
  return {run:()=>deletionTick(config,"access",1000,send),calls};
}
describe("confirmed account deletion",()=>{
  it("only accepts exact owner prefixes and known namespaces",()=>{
    expect(cloudPrefix("pet-photos","alex")).toBe("pawly/pet-photos/alex/");
    expect(()=>cloudPrefix("pet-photos","alex/")).toThrow();
    expect(()=>cloudPrefix("other","alex")).toThrow();
  });
  it("disables exactly the authenticated job owner and waits for existing tokens",async()=>{
    const h=harness(0); await h.run();
    expect(h.calls[1].body).toEqual({localId:"alex",disableUser:true});
    const write=h.calls[2].body.writes[0];
    expect(write.currentDocument.updateTime).toBe("v1");
    expect(Date.parse(write.update.fields.nextAt.timestampValue)).toBeGreaterThan(3601000);
  });
  it("retains the page and owner index when Cloudinary fails",async()=>{
    const h=harness(1,{},429); await expect(h.run()).rejects.toThrow();
    expect(h.calls[1].url).toContain("prefix=pawly%2Fprofile-photos%2Falex%2F");
    expect(h.calls[2].body.writes[0].update.fields.status.stringValue).toBe("retrying");
    expect(h.calls[2].body.writes[0].update.fields.step.integerValue).toBe("1");
  });
  it("repeats partial media pages",async()=>{
    const h=harness(2,{partial:true,deleted:{photo:"deleted"}}); await h.run();
    expect(h.calls[2].body.writes[0].update.fields.step.integerValue).toBe("2");
  });
  it("finishes an interrupted deletion even if Auth was already removed",async()=>{
    const h=harness(folders.length+selectors.length+2,{error:{message:"USER_NOT_FOUND"}},400); await h.run();
    expect(h.calls[1].url).toContain("accounts:delete");
    expect(h.calls[2].body.writes.at(-1)).toEqual({delete:name,currentDocument:{updateTime:"v1"}});
  });
});
