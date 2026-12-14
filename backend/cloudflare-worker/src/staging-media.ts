// Only the staging Worker has this binding. The random URL is a read capability.
const origin = "https://pawly-api-staging.alexvilarrubla619.workers.dev";
export const mediaPath = "/v1/staging-media/";
const chunkSize = 8 * 1024 * 1024;
type Info = { mime: string; size: number };
export interface MediaKV {
  put(key: string, value: Uint8Array, options?: {metadata: Info}): Promise<void>;
  getWithMetadata(key: string, type: "arrayBuffer"): Promise<{value: ArrayBuffer|null; metadata: Info|null}>;
  get(key: string, type: "arrayBuffer"): Promise<ArrayBuffer|null>;
  delete(key: string): Promise<void>;
  list(options: {prefix: string; limit: number}): Promise<{keys: {name: string}[]; list_complete: boolean}>;
}
export interface MediaEnvironment {
  FIREBASE_PROJECT_ID?: string;
  STAGING_MEDIA?: MediaKV;
}
export function stagingMedia(env: MediaEnvironment) {
  return env.FIREBASE_PROJECT_ID === "pawly-staging-avilmar625" ? env.STAGING_MEDIA : undefined;
}

const valid = /^pawly\/[a-z-]+\/[a-zA-Z0-9_-]{1,128}\/[0-9a-f-]{36}\.(jpg|mp4|mov|webm|3gp)$/;
export function mediaKey(link: unknown) {
  const base = origin + mediaPath;
  if (typeof link !== "string" || !link.startsWith(base)) return;
  const key = link.slice(base.length);
  return valid.test(key) ? key : undefined;
}
const part = (key: string, i: number) => i ? key + ":" + i : key;

// Store at most 8 MiB per KV entry, including for 40 MiB videos. Publish part zero last.
export async function saveMedia(kv: MediaKV, id: string, ext: string, mime: string, maximum: number,
                                length: number|undefined, first: Uint8Array[], reader: ReadableStreamDefaultReader<Uint8Array>) {
  const key = id + "." + ext;
  if (!valid.test(key)) throw Error("Invalid media key");
  let size = 0, index = 0, filled = 0;
  let buffer = new Uint8Array(Math.min(maximum, chunkSize));
  const head = buffer;
  try {
    while (true) {
      const bytes = first.shift() ?? (await reader.read()).value;
      if (!bytes) break;
      size += bytes.length;
      if (size > maximum) throw RangeError("Media too large");
      let offset = 0;
      while (offset < bytes.length) {
        if (filled === buffer.length) {
          if (index) await kv.put(part(key,index), buffer);
          index++;
          buffer = new Uint8Array(chunkSize);
          filled = 0;
        }
        const count = Math.min(buffer.length - filled, bytes.length - offset);
        buffer.set(bytes.subarray(offset,offset+count),filled);
        offset += count;
        filled += count;
      }
    }
    if (length !== undefined && length !== size) throw Error("Incomplete media");
    if (index) await kv.put(part(key,index), buffer.subarray(0,filled));
    await kv.put(key,head.subarray(0,Math.min(size,chunkSize)),{metadata:{mime,size}});
    return Response.json({public_id:id, secure_url:origin+mediaPath+key, resource_type:ext==="jpg"?"image":"video"});
  } catch (error) {
    for (let i=1;i<=index;i++) await kv.delete(part(key,i)).catch(()=>{});
    return new Response(null,{status:error instanceof RangeError ? 413 : 503});
  }
}

export async function serveMedia(request: Request, kv: MediaKV) {
  const key = mediaKey(request.url);
  const missing = () => new Response(null,{status:404,headers:{"cache-control":"no-store"}});
  if (!key) return missing();
  const {value,metadata} = await kv.getWithMetadata(key,"arrayBuffer");
  if (!value || !metadata) return missing();
  const {size,mime} = metadata;
  const range = request.headers.get("Range");
  let start=0, end=size-1;
  if (range) {
    const m=/^bytes=(\d*)-(\d*)$/.exec(range);
    const invalid=()=>new Response(null,{status:416,headers:{"content-range":"bytes */"+size}});
    if (!m || (!m[1] && !m[2])) return invalid();
    start=m[1] ? Number(m[1]) : Math.max(0,size-Number(m[2]));
    if (m[1] && m[2]) end=Math.min(end,Number(m[2]));
    if (end<start) return invalid();
  }
  const headers=new Headers({"content-type":mime,"content-length":String(end-start+1),"accept-ranges":"bytes",
    "cache-control":"private, no-store","x-content-type-options":"nosniff","referrer-policy":"no-referrer",
    "content-security-policy":"default-src 'none'; sandbox"});
  if (range) headers.set("content-range","bytes "+start+"-"+end+"/"+size);
  let i=Math.floor(start/chunkSize);
  const body=request.method==="HEAD" ? null : new ReadableStream<Uint8Array>({
    async pull(controller) {
      const base=i*chunkSize;
      const data=i===0 ? value : await kv.get(part(key,i),"arrayBuffer");
      if (!data) throw Error("Missing media part");
      controller.enqueue(new Uint8Array(data).subarray(Math.max(0,start-base),end-base+1));
      if (++i*chunkSize>end) controller.close();
    }
  });
  return new Response(body,{status:range?206:200,headers});
}

export async function deleteMedia(kv: MediaKV,key: string) {
  if (!valid.test(key)) throw Error("Invalid media key");
  // Include all possible trailing parts, even if an earlier deletion was interrupted.
  const count=key.endsWith(".jpg") ? 1 : 5;
  for(let i=0;i<count;i++) await kv.delete(part(key,i));
}

export async function purgePage(kv: MediaKV,prefix: string) {
  const page=await kv.list({prefix,limit:20});
  for (const key of page.keys) await kv.delete(key.name);
  return page.list_complete;
}
