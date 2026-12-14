import { saveMedia, stagingMedia, type MediaEnvironment } from "./staging-media";
import { cloudPrefix, folders } from "./account-deletion";

interface MediaConfig extends MediaEnvironment {
  CLOUDINARY_CLOUD_NAME?: string;
  CLOUDINARY_API_KEY?: string;
  CLOUDINARY_API_SECRET?: string;
}
const encoder = new TextEncoder();
const reply = (code: number, error: string) => Response.json({error}, {status:code});
const formats: Record<string,string> = {"image/jpeg":"jpg","video/mp4":"mp4","video/quicktime":"mov","video/webm":"webm","video/3gpp":"3gp"};
function matchesHeader(data: Uint8Array, ext: string): boolean {
  if (ext === "jpg") return data[0]===255 && data[1]===216 && data[2]===255;
  if (ext === "webm") return [26,69,223,163].every((v,i)=>data[i]===v);
  return String.fromCharCode(...data.slice(4,8))==="ftyp";
}

export async function uploadMedia(request: Request, config: MediaConfig, folder: string, uid: string|null, send = fetch) {
  if (!uid) return reply(401,"Authentication required");
  if (!folders.includes(folder)) return reply(400,"Unknown folder");
  const kind = folder.endsWith("-videos") ? "video" : "image";
  const mime = request.headers.get("content-type") ?? "";
  const ext = formats[mime];
  if (!ext || !mime.startsWith(kind+"/")) return reply(415,"Unsupported media type");
  const declared = request.headers.get("content-length");
  const length = declared === null ? undefined : Number(declared);
  const limit = (kind === "image" ? 8 : 40)*1024*1024;
  if (!request.body || (length !== undefined && (!Number.isSafeInteger(length) || length < 12 || length > limit))) return reply(413,"Invalid media size");
  const {CLOUDINARY_CLOUD_NAME:cloud,CLOUDINARY_API_KEY:key,CLOUDINARY_API_SECRET:secret}=config;
  const storage = stagingMedia(config);
  if (!storage && (!cloud || !key || !secret)) return reply(503,"Upload service not configured");
  const reader = request.body.getReader();
  const first:Uint8Array[] = [];
  const maximum = length ?? limit;
  let received = 0;
  let exceeded = false;
  let complete = false;
  try {
    while (received < 12) {
      const item = await reader.read();
      if (item.done) return reply(400,"Incomplete file");
      first.push(item.value);
      received += item.value.byteLength;
      if (received>maximum) return reply(413,"Invalid media size");
    }
    const header = new Uint8Array(12);
    let offset=0;
    for (const chunk of first) {
      const prefix=chunk.subarray(0,12-offset);
      header.set(prefix,offset); offset+=prefix.length;
    }
    if (!matchesHeader(header,ext)) return reply(415,"Invalid file header");
    const publicId = cloudPrefix(folder,uid)+crypto.randomUUID();
    if (storage) return await saveMedia(storage,publicId,ext,mime,maximum,length,first,reader);
    if (!cloud || !key || !secret) return reply(503,"Upload service not configured");
    const params = new URLSearchParams({allowed_formats:ext,overwrite:"false",public_id:publicId,timestamp:String(Math.floor(Date.now()/1000))});
    const entries: string[] = [];
    params.forEach((v,k) => entries.push(k+"="+v));
    const signed=entries.sort().join("&");
    const digest=await crypto.subtle.digest("SHA-256",encoder.encode(signed+secret));
    params.set("signature",Array.from(new Uint8Array(digest),v=>v.toString(16).padStart(2,"0")).join(""));
    params.set("api_key",key);
    const boundary="pawly-"+crypto.randomUUID();
    let preamble="";
    params.forEach((v,k)=>{preamble+=`--${boundary}\r\nContent-Disposition: form-data; name="${k}"\r\n\r\n${v}\r\n`;});
    preamble+=`--${boundary}\r\nContent-Disposition: form-data; name="file"; filename="media.${ext}"\r\nContent-Type: ${mime}\r\n\r\n`;
    const stream=new ReadableStream<Uint8Array>({
      start(c){c.enqueue(encoder.encode(preamble)); for (const chunk of first) c.enqueue(chunk); first.length=0;},
      async pull(c){
        const {done,value}=await reader.read();
        if (done) {
          if (length !== undefined && received!==length) {c.error(Error("Truncated media"));return;}
          c.enqueue(encoder.encode(`\r\n--${boundary}--\r\n`)); complete=true; c.close();return;
        }
        received+=value.byteLength;
        if (received>maximum) {exceeded=true; c.error(Error("Media exceeds declared length")); await reader.cancel();return;}
        c.enqueue(value);
      },
      cancel(){return reader.cancel();}
    });
    const res=await send(`https://api.cloudinary.com/v1_1/${encodeURIComponent(cloud)}/${kind}/upload`,
      {method:"POST",redirect:"error",headers:{"content-type":"multipart/form-data; boundary="+boundary},body:stream});
    if (exceeded) return reply(413,"Invalid media size");
    if (!res.ok) return reply(502,"Media provider rejected upload");
    const asset=await res.json() as {public_id?:string;secure_url?:string;resource_type?:string;bytes?:number};
    const url = typeof asset.secure_url === "string" ? new URL(asset.secure_url) : undefined;
    if (!complete || asset.public_id!==publicId || asset.resource_type!==kind || asset.bytes!==received ||
      !url || url.origin!=="https://res.cloudinary.com" || url.username || url.password || url.search || url.hash ||
      !url.pathname.startsWith("/"+cloud+"/"+kind+"/upload/") ||
      !(url.pathname.endsWith("/"+publicId) || url.pathname.endsWith("/"+publicId+"."+ext))) return reply(502,"Unexpected provider response");
    return Response.json({public_id:publicId,secure_url:asset.secure_url,resource_type:kind});
  } catch {
    if (exceeded) return reply(413,"Invalid media size");
    return reply(502,"Upload interrupted");
  } finally { await reader.cancel().catch(()=>{}); }
}
