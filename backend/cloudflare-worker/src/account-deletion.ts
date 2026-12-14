import { purgePage, stagingMedia, type MediaEnvironment } from "./staging-media.ts";
// Only Firestore rules can admit a client job. The scheduler alone advances it.
interface Config extends MediaEnvironment {
  FIREBASE_PROJECT_ID: string;
  CLOUDINARY_CLOUD_NAME?: string;
  CLOUDINARY_API_KEY?: string;
  CLOUDINARY_API_SECRET?: string;
}
type Fields = Record<string, any>;
type Document = { name: string; fields?: Fields; updateTime?: string };
type Write = Record<string, unknown>;
type Selector = { collection: string; field: string; group?: boolean; array?: boolean };
const equal = (collection: string, field: string, group = false): Selector => ({collection, field, group});
export const selectors: Selector[] = [
  equal("posts","authorId"), equal("sharedPets","ownerUid"), equal("events","organizerUid"),
  equal("petInvitations","ownerUid"), equal("petInvitations","inviteeUid"),
  equal("lostPetAlerts","authorUid"), equal("communityPlaces","authorUid"), equal("usernames","uid"),
  equal("phoneDirectory","uid"), equal("phoneVerificationTokens","uid"), equal("phoneDiscoveryLimits","uid"),
  equal("communityPlaceSubmissionLimits","uid"), equal("pushDispatches","actorUid"), equal("pushDispatches","recipientUid"),
  equal("comments","authorId",true), equal("messages","senderId",true), equal("privateParts","owner",true),
  equal("notifications","actorId",true), equal("interested","uid",true),
  ...["following","followers","blocked","blockedBy","members"].map(c => equal(c,"uid",true)),
  {collection:"posts",field:"likedBy",array:true}, {collection:"conversations",field:"participants",array:true},
  equal("cloudinaryAssets","uid")
];
export const folders = ["profile-photos","dog-photos","pet-photos","post-photos","message-photos","diary-photos",
  "post-videos","message-videos","pet-videos","diary-videos"];
const stamp = (time: number) => ({timestampValue:new Date(time).toISOString()});
const str = (value: string) => ({stringValue:value});
const integer = (value: number) => ({integerValue:String(value)});
const uidPattern = /^[a-zA-Z0-9_-]{1,128}$/;
const guarded = (doc: Document) => doc.updateTime ? {currentDocument:{updateTime:doc.updateTime}} : {};
const remove = (doc: Document) => ({delete:doc.name, ...guarded(doc)});

export function cloudPrefix(folder: string, uid: string) {
  if (!folders.includes(folder) || !uidPattern.test(uid)) throw Error("Invalid media scope");
  return `pawly/${folder}/${uid}/`;
}

export async function deletionTick(config: Config, token: string, now = Date.now(), send = fetch) {
  const nameRoot = `projects/${config.FIREBASE_PROJECT_ID}/databases/(default)/documents`;
  const api = "https://firestore.googleapis.com/v1/";
  const root = api + nameRoot;
  const headers = {authorization:`Bearer ${token}`, "content-type":"application/json"};
  let remaining = 48; // Workers Free allows 50; OAuth and a spare request are outside this function.
  let allowance = remaining;
  async function limitedSend(url: string, init: RequestInit) {
    if (allowance <= 0 || remaining <= 0) throw Error("Deletion request budget exhausted");
    allowance--; remaining--;
    return send(url,init);
  }
  async function call(url: string, body?: unknown) {
    const response = await limitedSend(url,{method: body === undefined ? "GET" : "POST",headers,body:JSON.stringify(body)});
    if (!response.ok) throw Error(`Firestore returned ${response.status}`);
    return response.json() as Promise<any>;
  }
  async function query(collection: string, field: string, value: unknown, op="EQUAL", group=false, limit=30): Promise<Document[]> {
    const rows = await call(root+":runQuery",{structuredQuery:{from:[{collectionId:collection,allDescendants:group}],
      where:{fieldFilter:{field:{fieldPath:field},op,value}},limit}});
    return rows.flatMap((row: { document?: Document }) => row.document ? [row.document] : []);
  }
  const jobs = await query("accountDeletionJobs","nextAt",stamp(now),"LESS_THAN_OR_EQUAL",false,3);
  let failed = false;
  for (const [index,job] of jobs.entries()) {
    allowance = Math.floor(remaining / (jobs.length-index));
    try { await processJob(job); } catch { failed = true; }
  }
  if (failed) throw Error("Account deletion job needs retry");
  return jobs.length > 0;

  async function processJob(job: Document) {
    const uid = job.name.slice((nameRoot+"/accountDeletionJobs/").length);
    if (!uidPattern.test(uid) || job.name !== nameRoot+"/accountDeletionJobs/"+uid) throw Error("Invalid job scope");
    const fields = job.fields ?? {};
    const step = Number(fields.step?.integerValue ?? 0);
    const commit = (writes: Write[]) => call(root+":commit",{writes});
    let traversal: Frame[] = [];
    const checkpoint = (next: number, when=now, status="processing", writes: Write[]=[]) =>
      commit([...writes,{update:{name:job.name,fields:{status:str(status),nextAt:stamp(when),step:integer(next),
        ...(traversal.length ? {treeCursor:str(JSON.stringify(traversal))} : {})}},...guarded(job)}]);

    async function auth(action: string, extra: Record<string,unknown> = {}) {
      const res = await limitedSend(`https://identitytoolkit.googleapis.com/v1/projects/${config.FIREBASE_PROJECT_ID}/accounts:${action}`,
        {method:"POST", headers, body:JSON.stringify({localId:uid,...extra})});
      if (res.ok) return;
      const err = await res.json() as {error?:{message?:string}};
      if (err.error?.message !== "USER_NOT_FOUND") throw Error("Firebase Auth operation failed");
    }
    // Persist the ancestry and collection cursor with the deletes. Document pages are
    // reread after a commit, so no page offset can skip children that move on deletion.
    type Frame = {name:string; updateTime?:string; collection?:string; next?:string; last?:boolean};
    const frame = (doc:Document):Frame => ({name:doc.name,updateTime:doc.updateTime});
    const previous:Frame[] = JSON.parse(fields.treeCursor?.stringValue ?? "[]");
    async function tree(doc: Document, writes:Write[]): Promise<boolean> {
      const stack:Frame[] = previous[0]?.name === doc.name && previous[0]?.updateTime === doc.updateTime ? previous : [frame(doc)];
      const pages = new Map<Frame,{children:Document[];more:boolean}>();
      const removed = new Set<string>();
      while (stack.length) {
        const current = stack[stack.length-1];
        if (!current.collection && current.last) {
          writes.push(remove(current));
          removed.add(current.name);
          stack.pop();
          continue;
        }
        if (allowance <= 2 || writes.length >= 100) break;
        const url = api + current.name.split("/").map(encodeURIComponent).join("/");
        if (!current.collection) {
          const ids = await call(url+":listCollectionIds",{pageSize:1,pageToken:current.next ?? ""});
          current.collection = ids.collectionIds?.[0];
          current.next = ids.nextPageToken;
          current.last = !ids.nextPageToken;
          continue;
        }
        let page = pages.get(current);
        if (!page) {
          const batch = await call(url+"/"+encodeURIComponent(current.collection)+"?pageSize=40&showMissing=true&mask.fieldPaths=__name__");
          page = {children:(batch.documents ?? []).filter((d:Document)=>!removed.has(d.name)),more:!!batch.nextPageToken};
          pages.set(current,page);
        }
        const child = page.children.pop();
        if (child) { stack.push(frame(child)); continue; }
        if (page.more) break; // Commit this page before listing the shortened collection.
        current.collection = undefined;
        pages.delete(current);
      }
      traversal = stack;
      return !stack.length;
    }
    try {
      if (step === 0) {
        // Existing Firebase ID tokens and signatures must expire before the last sweep.
        await auth("update",{disableUser:true});
        await checkpoint(1,now+65*60_000);
      } else if (step <= folders.length) {
        const folder = folders[step-1];
        const storage = stagingMedia(config);
        if (storage) {
          const complete = await purgePage(storage,cloudPrefix(folder,uid));
          await checkpoint(complete ? step+1 : step);
        } else {
          if (!config.CLOUDINARY_CLOUD_NAME || !config.CLOUDINARY_API_KEY || !config.CLOUDINARY_API_SECRET) throw Error("Cloudinary configuration missing");
          const kind = folder.endsWith("-videos") ? "video" : "image";
          const params = new URLSearchParams({prefix:cloudPrefix(folder,uid),invalidate:"true"});
          const res = await limitedSend(`https://api.cloudinary.com/v1_1/${encodeURIComponent(config.CLOUDINARY_CLOUD_NAME)}/resources/${kind}/upload?${params}`,
            {method:"DELETE",headers:{authorization:"Basic "+btoa(config.CLOUDINARY_API_KEY+":"+config.CLOUDINARY_API_SECRET)}});
          if (!res.ok) throw Error("Cloudinary deletion failed");
          const result = await res.json() as {partial?:boolean;deleted?:Record<string,string>};
          if (!result.deleted || Object.values(result.deleted).some(v=>v!=="deleted" && v!=="not_found")) throw Error("Cloudinary did not confirm deletion");
          await checkpoint(result.partial ? step : step+1);
        }
      } else if (step <= folders.length+selectors.length) {
        const s = selectors[step-folders.length-1];
        const docs = await query(s.collection,s.field,str(uid),s.array ? "ARRAY_CONTAINS":"EQUAL",s.group);
        const writes: Write[] = [];
        for (const doc of docs) {
          if (s.collection==="conversations") {
            const rest=(doc.fields?.participants?.arrayValue?.values ?? []).filter((v:any)=>v.stringValue!==uid);
            const names={...doc.fields?.participantNames?.mapValue?.fields}, photos={...doc.fields?.participantPhotos?.mapValue?.fields};
            delete names[uid]; delete photos[uid];
            writes.push({update:{name:doc.name,fields:{participants:{arrayValue:{values:rest}},
              participantNames:{mapValue:{fields:names}},participantPhotos:{mapValue:{fields:photos}}}},
              updateMask:{fieldPaths:["participants","participantNames","participantPhotos","lastMessage","lastSenderId"]},...guarded(doc)});
          } else if (s.field==="likedBy") {
            const likes=(doc.fields?.likedBy?.arrayValue?.values ?? []).filter((v:any)=>v.stringValue!==uid);
            writes.push({update:{name:doc.name,fields:{likedBy:{arrayValue:{values:likes}},likeCount:integer(likes.length)}},
              updateMask:{fieldPaths:["likedBy","likeCount"]},...guarded(doc)});
          } else if (["posts","sharedPets","events","messages"].includes(s.collection)) {
            if (!await tree(doc,writes) || allowance <= 2 || writes.length >= 100) break;
          } else {
            writes.push(remove(doc));
          }
        }
        await checkpoint(docs.length ? step : step+1,now,"processing",writes);
      } else if (step === folders.length+selectors.length+1) {
        const writes:Write[] = [];
        const finished = await tree({name:nameRoot+"/users/"+uid},writes);
        await checkpoint(finished ? step+1 : step,now,"processing",writes);
      } else {
        await auth("delete");
        await commit([...["usernameReservations","postPublishLimits","lostPetSubscriptions","accountDeletionRequests"]
          .map(c=>({delete:nameRoot+"/"+c+"/"+uid})),remove(job)]);
      }
      return true;
    } catch (error) {
      // Delay a failing job so a provider outage or conflicting update cannot starve others.
      traversal = [];
      await checkpoint(step,now+5*60_000,"retrying");
      throw error;
    }
  }
}
