import {describe, expect, it, vi} from "vitest";
import {uploadMedia} from "./media-upload";

const config = {CLOUDINARY_CLOUD_NAME:"fixture", CLOUDINARY_API_KEY:"fixture", CLOUDINARY_API_SECRET:"fixture"};
const limit = 40 * 1024 * 1024;
const chunk = new Uint8Array(64 * 1024);
const header = new Uint8Array([0,0,0,12,102,116,121,112,0,0,0,0]);

function video(bytes: number, options: {declared?:number; disconnect?:boolean; mime?:string} = {}) {
  let sent = 0;
  const body = new ReadableStream<Uint8Array>({
    pull(controller) {
      if (!sent) { controller.enqueue(header); sent = header.length; return; }
      if (options.disconnect && sent >= 65536) { controller.error(Error("Disconnected")); return; }
      const size = Math.min(chunk.length, bytes-sent);
      if (!size) { controller.close(); return; }
      controller.enqueue(chunk.subarray(0,size)); sent += size;
    }
  });
  const headers = new Headers();
  if (options.mime !== "") headers.set("Content-Type", options.mime ?? "video/mp4");
  if (options.declared !== undefined) headers.set("Content-Length", String(options.declared));
  return new Request("https://pawly.test/v1/media/upload/post-videos",
    {method:"POST", headers, body, duplex:"half"} as RequestInit);
}

// Consume the signed multipart stream without allocating a second copy of the video.
const provider = async (_url:RequestInfo|URL, init?:RequestInit) => {
  const reader = (init!.body as ReadableStream<Uint8Array>).getReader();
  const preamble = new TextDecoder().decode((await reader.read()).value);
  const id = /name="public_id"\r\n\r\n([^\r]+)/.exec(preamble)![1];
  let total = 0;
  let last = new Uint8Array();
  for (;;) {
    const {value,done} = await reader.read();
    if (done) break;
    total += value!.length;
    last = new Uint8Array(value!);
  }
  expect(new TextDecoder().decode(last)).toMatch(/--\r\n$/);
  return Response.json({public_id:id, resource_type:"video", bytes:total-last.length,
    secure_url:"https://res.cloudinary.com/fixture/video/upload/v1/"+id+".mp4"});
};
const upload = (request: Request, send = provider) => uploadMedia(request,config,"post-videos","owner",send);

describe("video stream boundaries", () => {
  it("accepts exactly 40 MiB with or without a Content-Length", async () => {
    for (const declared of [undefined,limit]) {
      expect((await upload(video(limit,{declared}))).status).toBe(200);
    }
  });
  it("counts chunked bytes and rejects excess and missing media type", async () => {
    expect((await upload(video(limit+1))).status).toBe(413);
    const send = vi.fn(provider);
    expect((await upload(video(90,{mime:""}),send)).status).toBe(415);
    expect((await upload(video(90,{declared:limit+1}),send)).status).toBe(413);
    expect(send).not.toHaveBeenCalled();
  });
  it("returns an error on mid-stream disconnect and accepts a fresh complete retry", async () => {
    const send = vi.fn(provider);
    expect((await upload(video(150000,{disconnect:true}),send)).status).toBe(502);
    expect((await upload(video(150000),send)).status).toBe(200);
    expect(send).toHaveBeenCalledTimes(2);
  });
  it("rejects malformed or mismatched provider receipts", async () => {
    for (const rewrite of [(asset:Record<string,unknown>)=>({...asset,bytes:0}),
      (asset:Record<string,unknown>)=>({...asset,secure_url:"https://res.cloudinary.com/fixture/video/upload/other.mp4"}),
      (asset:Record<string,unknown>)=>({...asset,public_id:"other"})]) {
      const result = await upload(video(340),async (url,init) => Response.json(rewrite(await (await provider(url,init)).json())));
      expect(result.status).toBe(502);
    }
    expect((await upload(video(340),async () => new Response("invalid JSON"))).status).toBe(502);
  });
});
