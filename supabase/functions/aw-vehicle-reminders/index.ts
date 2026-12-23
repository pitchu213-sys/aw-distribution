// Backend-only web push. No secret is included in this source.
import webpush from "npm:web-push@3.6.7";
type Job={id:string;endpoint:string;p256dh:string;auth:string;document_id:string;kind?:"invoice"|"cheque"|"expense"|"expense_cheque"};
const url=Deno.env.get("SUPABASE_URL")!;
const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
function allowed(raw:string):boolean{
 try{const u=new URL(raw);return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&(/^(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)$/i.test(u.hostname));}catch{return false}
}
async function rpc(name:string,body:unknown){
 const res=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{"content-type":"application/json","apikey":key,"authorization":"Bearer "+key},body:JSON.stringify(body)});
 if(!res.ok)return {ok:false,data:null};return {ok:true,data:await res.json().catch(()=>null)};
}
Deno.serve(async(req)=>{
 if(req.method!=="POST")return new Response("Method not allowed",{status:405});
 const token=req.headers.get("x-aw-cron-token");
 if(!token||!/^[a-f0-9]{64}$/.test(token))return new Response("Unauthorized",{status:401});
 const claim=await rpc("aw_push_claim",{p_token:token});
 if(!claim.ok||!claim.data)return new Response("Unauthorized or unavailable",{status:403});
 const supplier=await rpc("aw_supplier_push_claim",{p_token:token});
 const config=claim.data as {public_key:string;private_key:string;jobs:Job[]};
 if(supplier.ok&&supplier.data){const next=supplier.data as {jobs:Job[]};config.jobs.push(...next.jobs)}
 let accepted=0,failed=0;
 // Send no customer, driver, cash, or vehicle identity details to lock screens.
 for(const j of config.jobs){
  let status=400;
  if(allowed(j.endpoint)){
   try{const res=await webpush.sendNotification({endpoint:j.endpoint,keys:{p256dh:j.p256dh,auth:j.auth}},JSON.stringify({title:"AW Distribution",body:j.kind==="expense"||j.kind==="expense_cheque"?"Une échéance de dépense approche ou a expiré. Consultez Dépenses.":j.kind?"Une échéance fournisseur approche ou a expiré. Consultez Comptes fournisseurs.":"Une échéance véhicule approche ou a expiré. Consultez Mon véhicule.",tag:(j.kind==="expense"||j.kind==="expense_cheque"?"aw-expense-":j.kind?"aw-supplier-":"aw-vehicle-")+j.document_id}),{TTL:21600,urgency:"normal",timeout:8000,vapidDetails:{subject:url,publicKey:config.public_key,privateKey:config.private_key}});status=res.statusCode;}
   catch(e){status=Number((e as {statusCode?:number}).statusCode)||503;}
  }
  const ack=await rpc(j.kind?"aw_supplier_push_ack":"aw_push_ack",{p_id:j.id,p_status:status});
  if(status>=200&&status<300&&ack.ok)accepted++;else failed++;
 }
 return Response.json({claimed:config.jobs.length,accepted,failed});
});
