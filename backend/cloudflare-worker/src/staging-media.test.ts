import {describe,expect,it,vi} from "vitest";
import {uploadMedia} from "./media-upload";
import {deleteMedia,mediaKey,purgePage,serveMedia,stagingMedia,type MediaKV} from "./staging-media";

function setup() {
  const values = new Map<string,{value:ArrayBuffer;metadata:{size:number;mime:string}|null}>();
  const kv: MediaKV = {
    async put(key,value,options) { values.set(key,{value:value.slice().buffer,metadata:options?.metadata??null}); },
    async getWithMetadata(key) { return values.get(key)??{value:null,metadata:null}; },
    async get(key) { return values.get(key)?.value??null; },
    async delete(key) { values.delete(key); },
    async list({prefix,limit}) {
      const keys=[...values.keys()].filter(name=>name.startsWith(prefix)).map(name=>({name}));
      return {keys:keys.slice(0,limit),list_complete:keys.length<=limit};
    }
  };
  return {kv,values,env:{FIREBASE_PROJECT_ID:"pawly-staging-avilmar625",STAGING_MEDIA:kv}};
}
const jpeg=new Uint8Array([255,216,255,1,2,3,4,5,6,7,8,9]);
function file(body:Uint8Array=jpeg,mime="image/jpeg",length=body.byteLength) {
  return new Request("https://pawly.test",{method:"POST",body:body.slice().buffer,
    headers:{"content-type":mime,"content-length":String(length)}});
}
describe("isolated staging media",()=>{
  it("uses the existing upload checks and never falls back to test storage in production",async()=>{
    const {env,values}=setup();
    const prod={...env,FIREBASE_PROJECT_ID:"pawly-83dca"};
    expect(stagingMedia(prod)).toBeUndefined();
    expect((await uploadMedia(file(),prod,"pet-photos","me")).status).toBe(503);
    expect((await uploadMedia(file(),env,"pet-photos",null)).status).toBe(401);
    expect((await uploadMedia(file(),env,"pet-photos","../me")).ok).toBe(false);
    expect((await uploadMedia(file(new Uint8Array(12)),env,"pet-photos","me")).status).toBe(415);
    expect((await uploadMedia(file(jpeg,"image/jpeg",30),env,"pet-photos","me")).ok).toBe(false);
    expect(values.size).toBe(0);
  });
  it("round-trips an image by unguessable link and supports deletion",async()=>{
    const {env,kv}=setup();
    const external=vi.fn();
    const response=await uploadMedia(file(),env,"pet-photos","me",external);
    expect(external).not.toHaveBeenCalled();
    const asset=await response.json() as {secure_url:string; public_id:string};
    const link=asset.secure_url;
    expect(mediaKey(link)).toBe(asset.public_id+".jpg");
    expect(mediaKey(link+"?x")).toBeUndefined();
    expect(mediaKey(link.replace("-staging",""))).toBeUndefined();
    const returned=await serveMedia(new Request(link),kv);
    expect(returned.headers.get("content-type")).toBe("image/jpeg");
    expect(new Uint8Array(await returned.arrayBuffer())).toEqual(jpeg);
    await deleteMedia(kv,mediaKey(link)!);
    expect((await serveMedia(new Request(link),kv)).status).toBe(404);
  });
  it("supports seeking across parts, HEAD and deletion scoped to one owner",async()=>{
    const {env,kv,values}=setup();
    const boundary=8*1024*1024;
    const bytes=new Uint8Array(boundary+8);
    bytes.set([102,116,121,112],4);
    bytes.set([71,72,73,74],boundary-2);
    const response=await uploadMedia(file(bytes,"video/mp4"),env,"pet-videos","me");
    const {secure_url:link}=await response.json() as {secure_url:string};
    expect(values.size).toBe(2);
    const range=(value:string)=>serveMedia(new Request(link,{headers:{range:value}}),kv);
    const result=await range("bytes="+(boundary-2)+"-"+(boundary+1));
    expect(result.status).toBe(206);
    expect([...new Uint8Array(await result.arrayBuffer())]).toEqual([71,72,73,74]);
    expect((await range("bytes=99999999-")).status).toBe(416);
    const head=await serveMedia(new Request(link,{method:"HEAD"}),kv);
    expect(head.headers.get("content-length")).toBe(String(bytes.length));
    expect(head.body).toBeNull();
    await uploadMedia(file(),env,"pet-photos","another");
    expect(await purgePage(kv,"pawly/pet-videos/me/")).toBe(true);
    expect(values.size).toBe(1);
    expect([...values.keys()][0]).toContain("pet-photos/another/");
  });
});
