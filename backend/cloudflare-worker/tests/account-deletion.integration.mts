import {deletionTick, folders, selectors} from "../src/account-deletion.ts";
import assert from "node:assert/strict";
const project="demo-pawly", fs="http://127.0.0.1:8080/v1/projects/"+project+"/databases/(default)/documents";
const identity="http://127.0.0.1:9099/identitytoolkit.googleapis.com";
const headers={authorization:"Bearer owner","content-type":"application/json"};
async function req(url:string,method:string,body?:object) {
 const r=await fetch(url,{headers,method,body:JSON.stringify(body)}); const t=await r.text();
 if(!r.ok)throw Error(r.status+" "+t.slice(0,800)); return t?JSON.parse(t):{};
}
const account=await req(identity+"/v1/accounts:signUp?key=fixture","POST",{email:"demo-delete@example.test",password:"test-password",returnSecureToken:true});
const uid=account.localId, str=(s:string)=>({stringValue:s});
const doc=(path:string,fields:object)=>req(fs+"/"+path,"PATCH",{fields});
await doc("accountDeletionJobs/"+uid,{status:str("queued"),nextAt:{timestampValue:new Date().toISOString()}});
await doc("users/"+uid,{uid:str(uid)});
await doc("users/"+uid+"/petCare/missing/tasks/pill",{title:str("demo")});
await doc("posts/owned",{authorId:str(uid)});
await doc("posts/owned/comments/other",{authorId:str("other")});
await doc("posts/other",{authorId:str("other")});
await doc("posts/other/comments/mine",{authorId:str(uid)});
await doc("conversations/test/messages/voice",{senderId:str(uid)});
await doc("conversations/test/messages/voice/privateParts/0",{owner:str(uid)});
await doc("conversations/test/messages/safe",{senderId:str("other")});
await doc("cloudinaryAssets/mine",{uid:str(uid)});
const count = 1024;
const prefix = "projects/"+project+"/databases/(default)/documents/";
for(let start=0; start<count; start+=400){
 const writes=Array.from({length:Math.min(count-start,400)},(_,i)=>({update:{
   name:prefix+"users/"+uid+"/history/item"+(start+i),fields:{value:str("fixture")}
 }}));
 await req(fs+":commit","POST",{writes});
}
const peer = await req(identity+"/v1/accounts:signUp?key=fixture","POST",{email:"demo-delete2@example.test",password:"test-password",returnSecureToken:true});
await doc("accountDeletionJobs/"+peer.localId,{status:str("queued"),nextAt:{timestampValue:new Date().toISOString()}});
const config={FIREBASE_PROJECT_ID:project,CLOUDINARY_CLOUD_NAME:"fixture",CLOUDINARY_API_KEY:"key",CLOUDINARY_API_SECRET:"secret"};
const cloud:string[]=[];
async function send(input:any,init:any) {
 calls++;
 let url=String(input);
 if(url.endsWith(":commit")) widest=Math.max(widest,JSON.parse(init.body).writes.length);

 if(url.startsWith("https://api.cloudinary.com/")){
   cloud.push(new URL(url).searchParams.get("prefix")!);return Response.json({deleted:{},partial:false});
 }
 url=url.replace("https://firestore.googleapis.com/v1/projects/"+project+"/databases/(default)/documents",fs)
 .replace("https://identitytoolkit.googleapis.com",identity);
 assert.match(url,/^http:\/\/127\.0\.0\.1:(8080|9099)\//);
 const result=await fetch(url,init); if(!result.ok) console.error("emulator",result.status,(await result.clone().text()).slice(0,450)); return result;
}
const start=Date.now(); let calls=0, widest=0, maxCalls=0, n=0;
for(;n<=200;n++){
 calls=0;
 await deletionTick(config,"owner",start+n*60000,send);
 maxCalls=Math.max(maxCalls,calls);
 assert.ok(calls<=48,"cron needs room for OAuth in the Free plan");
 if(n===0){
   const jobs=await Promise.all([uid,peer.localId].map(id=>req(fs+"/accountDeletionJobs/"+id,"GET")));
   assert.equal(jobs.filter(j=>j.fields?.step?.integerValue==="1").length,2,"both jobs must advance");
 }
 if(n===64) assert.equal((await fetch(fs+"/users/"+uid+"/history/item0",{headers})).status,200);
 if((await fetch(fs+"/accountDeletionJobs/"+uid,{headers})).status===404 &&
    (await fetch(fs+"/accountDeletionJobs/"+peer.localId,{headers})).status===404) break;
}
console.log({seeded:count, elapsedCronMinutes:n, widestCommit:widest, maxCalls});
assert.ok(n<=200,"Both accounts must finish in 200 minute ticks including the 65-minute wait");
assert.ok(widest>=20 && widest<=500,"batch size");
assert.equal((await req(fs+"/users/"+uid+"/history","GET")).documents?.length??0,0);
for(const path of ["accountDeletionJobs/"+uid,"users/"+uid,"users/"+uid+"/petCare/missing/tasks/pill","posts/owned","posts/owned/comments/other","posts/other/comments/mine","conversations/test/messages/voice/privateParts/0","cloudinaryAssets/mine"]){
 const r=await fetch(fs+"/"+path,{headers});assert.equal(r.status,404,path);
}
for(const path of ["posts/other","conversations/test/messages/safe"]){assert.equal((await fetch(fs+"/"+path,{headers})).status,200,path);}
const lookup=await req(identity+"/v1/projects/"+project+"/accounts:lookup","POST",{localId:[uid]});
assert.equal(lookup.users?.length??0,0);
assert.deepEqual(cloud.sort(),[uid,peer.localId].flatMap(id=>folders.map(f=>"pawly/"+f+"/"+id+"/")).sort());
console.log("Account removal across Auth + Firestore, missing ancestors, media prefixes and peer preservation passed", selectors.length);
