import {describe,expect,it,vi} from "vitest";
import {uploadMedia} from "./media-upload";
const cfg={CLOUDINARY_CLOUD_NAME:"test",CLOUDINARY_API_KEY:"key",CLOUDINARY_API_SECRET:"test-secret"};
const jpeg=new Uint8Array([255,216,255,1,2,3,4,5,6,7,8,9]);
function file(mime="image/jpeg",body=jpeg,length=body.byteLength){
  return new Request("https://pawly.test/v1/media/upload/post-photos",{method:"POST",
    headers:{"content-type":mime,"content-length":String(length)},body});
}
describe("signed media relay",()=>{
  it("rejects anonymous, unknown folders, invalid types, actual or declared oversize",async()=>{
    const send=vi.fn();
    expect((await uploadMedia(file(),cfg,"post-photos",null,send)).status).toBe(401);
    expect((await uploadMedia(file(),cfg,"../another","me",send)).status).toBe(400);
    expect((await uploadMedia(file("video/mp4"),cfg,"pet-photos","me",send)).status).toBe(415);
    expect((await uploadMedia(file("image/jpeg",new Uint8Array(12)),cfg,"post-photos","me",send)).status).toBe(415);
    expect((await uploadMedia(file("image/jpeg",jpeg,8388609),cfg,"post-photos","me",send)).status).toBe(413);
    expect((await uploadMedia(file("image/jpeg",new Uint8Array(15),12),cfg,"post-photos","me",send)).status).toBe(413);
    expect(send).not.toHaveBeenCalled();
  });
  it("never contacts a provider when a Cloudinary binding is missing", async () => {
    const send = vi.fn();
    for (const binding of Object.keys(cfg)) {
      const result = await uploadMedia(file(), {...cfg, [binding]: ""}, "post-photos", "me", send);
      expect(result.status).toBe(503);
      expect(await result.json()).toEqual({error:"Upload service not configured"});
    }
    expect(send).not.toHaveBeenCalled();
  });
  it("binds the owner, format and non-overwrite policy with a server signature",async()=>{
    const send=vi.fn(async (url:RequestInfo|URL,init?:RequestInit)=>{
      expect(String(url)).toBe("https://api.cloudinary.com/v1_1/test/image/upload");
      const form=await new Response(init?.body as ReadableStream,{headers:init?.headers}).formData();
      const id=String(form.get("public_id"));
      expect(id).toMatch(/^pawly\/post-photos\/me\/[a-f0-9-]+$/);
      expect(form.get("allowed_formats")).toBe("jpg");
      expect(form.get("overwrite")).toBe("false");
      const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode("allowed_formats=jpg&overwrite=false&public_id="+id+"&timestamp="+form.get("timestamp")+cfg.CLOUDINARY_API_SECRET));
      expect(form.get("signature")).toBe(Array.from(new Uint8Array(digest),v=>v.toString(16).padStart(2,"0")).join(""));
      expect((form.get("file") as Blob).size).toBe(jpeg.length);
      return Response.json({public_id:id,secure_url:"https://res.cloudinary.com/test/image/upload/"+id+".jpg",resource_type:"image",bytes:jpeg.length});
    });
    const res=await uploadMedia(file(),cfg,"post-photos","me",send);
    expect(res.status).toBe(200);
    expect(await res.text()).not.toContain("signature");
  });
  it("aborts a truncated stream before completing the provider's multipart body",async()=>{
    const send=async (_:RequestInfo|URL,init?:RequestInit)=>{await new Response(init?.body as ReadableStream).arrayBuffer();return Response.json({});};
    expect((await uploadMedia(file("image/jpeg",jpeg,30),cfg,"post-photos","me",send)).status).toBe(502);
  });
});
