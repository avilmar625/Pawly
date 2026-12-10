// Only Firestore rules can admit a client job. The scheduler alone advances it.
interface Config {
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
  async function call(url: string, body?: unknown) {
    const response = await send(url,{method: body === undefined ? "GET" : "POST",headers,body:JSON.stringify(body)});
    if (!response.ok) throw Error(`Firestore returned ${response.status}`);
    return response.json() as Promise<any>;
  }
  async function query(collection: string, field: string, value: unknown, op="EQUAL", group=false, limit=30): Promise<Document[]> {
    const rows = await call(root+":runQuery",{structuredQuery:{from:[{collectionId:collection,allDescendants:group}],
      where:{fieldFilter:{field:{fieldPath:field},op,value}},limit}});
    return rows.flatMap((row: { document?: Document }) => row.document ? [row.document] : []);
  }
  const [job] = await query("accountDeletionJobs","nextAt",stamp(now),"LESS_THAN_OR_EQUAL",false,1);
  if (!job) return false;
  const uid = job.name.slice((nameRoot+"/accountDeletionJobs/").length);
  if (!uidPattern.test(uid) || job.name !== nameRoot+"/accountDeletionJobs/"+uid) throw Error("Invalid job scope");
  const fields = job.fields ?? {};
  const step = Number(fields.step?.integerValue ?? 0);
  const commit = (writes: Write[]) => call(root+":commit",{writes});
  const checkpoint = (next: number, when=now, status="processing", writes: Write[]=[]) =>
    commit([...writes,{update:{name:job.name,fields:{status:str(status),nextAt:stamp(when),step:integer(next)}},...guarded(job)}]);

  async function auth(action: string, extra: Record<string,unknown> = {}) {
    const res = await send(`https://identitytoolkit.googleapis.com/v1/projects/${config.FIREBASE_PROJECT_ID}/accounts:${action}`,
      {method:"POST", headers, body:JSON.stringify({localId:uid,...extra})});
    if (res.ok) return;
    const err = await res.json() as {error?:{message?:string}};
    if (err.error?.message !== "USER_NOT_FOUND") throw Error("Firebase Auth operation failed");
  }
  // Descend through actual collections, including missing parent documents. Limit each
  // transaction to one page and only delete the parent after every child has gone.
  async function tree(doc: Document): Promise<{writes:Write[]; finished:boolean}> {
    const url = api + doc.name.split("/").map(encodeURIComponent).join("/");
    const childIds = await call(url+":listCollectionIds",{pageSize:1000});
    for (const id of childIds.collectionIds ?? []) {
      const result = await call(url+"/"+encodeURIComponent(id)+"?pageSize=20&showMissing=true&mask.fieldPaths=__name__");
      if (!result.documents?.length) continue;
      const child: Document = result.documents[0];
      const resultChild = await tree(child);
      return {writes:resultChild.writes,finished:false};
    }
    return {writes:[remove(doc)],finished:true};
  }
  try {
    if (step === 0) {
      // Existing Firebase ID tokens and signatures must expire before the last sweep.
      await auth("update",{disableUser:true});
      await checkpoint(1,now+65*60_000);
    } else if (step <= folders.length) {
      const folder = folders[step-1];
      if (!config.CLOUDINARY_CLOUD_NAME || !config.CLOUDINARY_API_KEY || !config.CLOUDINARY_API_SECRET) throw Error("Cloudinary configuration missing");
      const kind = folder.endsWith("-videos") ? "video" : "image";
      const params = new URLSearchParams({prefix:cloudPrefix(folder,uid),invalidate:"true"});
      const res = await send(`https://api.cloudinary.com/v1_1/${encodeURIComponent(config.CLOUDINARY_CLOUD_NAME)}/resources/${kind}/upload?${params}`,
        {method:"DELETE",headers:{authorization:"Basic "+btoa(config.CLOUDINARY_API_KEY+":"+config.CLOUDINARY_API_SECRET)}});
      if (!res.ok) throw Error("Cloudinary deletion failed");
      const result = await res.json() as {partial?:boolean;deleted?:Record<string,string>};
      if (!result.deleted || Object.values(result.deleted).some(v=>v!=="deleted" && v!=="not_found")) throw Error("Cloudinary did not confirm deletion");
      await checkpoint(result.partial ? step : step+1);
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
          writes.push(...(await tree(doc)).writes);
          break;
        } else {
          writes.push(remove(doc));
        }
      }
      await checkpoint(docs.length ? step : step+1,now,"processing",writes);
    } else if (step === folders.length+selectors.length+1) {
      const branch = await tree({name:nameRoot+"/users/"+uid});
      await checkpoint(branch.finished ? step+1 : step,now,"processing",branch.writes);
    } else {
      await auth("delete");
      await commit([...["usernameReservations","postPublishLimits","lostPetSubscriptions","accountDeletionRequests"]
        .map(c=>({delete:nameRoot+"/"+c+"/"+uid})),remove(job)]);
    }
    return true;
  } catch (error) {
    // Delay a failing job so a provider outage or conflicting update cannot starve others.
    await checkpoint(step,now+5*60_000,"retrying");
    throw error;
  }
}
