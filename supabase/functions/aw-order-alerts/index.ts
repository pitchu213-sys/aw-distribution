// Admin web push for new orders. Reuses the dedicated AW VAPID configuration.
import webpush from "npm:web-push@3.6.7";
type Job={id:string;order_id:string;endpoint:string;p256dh:string;auth:string};
const url=Deno.env.get("SUPABASE_URL")!;
const key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
function allowed(raw:string):boolean{
 try{const u=new URL(raw);return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&/^(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)$/i.test(u.hostname)}catch{return false}
}
async function rpc(name:string,body:unknown){
 const r=await fetch(url+"/rest/v1/rpc/"+name,{method:"POST",headers:{"content-type":"application/json",apikey:key,authorization:"Bearer "+key},body:JSON.stringify(body)});return r.ok?{ok:true,data:await r.json().catch(()=>null)}:{ok:false,data:null}
}
Deno.serve(async req=>{
 if(req.method!=="POST")return new Response("Method not allowed",{status:405});
 const token=req.headers.get("x-aw-cron-token");if(!token||!/^[a-f0-9]{64}$/.test(token))return new Response("Unauthorized",{status:401});
 const claim=await rpc("aw_order_push_claim",{p_token:token});if(!claim.ok||!claim.data)return new Response("Unauthorized or unavailable",{status:403});
 const cfg=claim.data as {public_key:string;private_key:string;jobs:Job[]};
 let accepted=0,failed=0;
 for(let i=0;i<cfg.jobs.length;i+=5)await Promise.all(cfg.jobs.slice(i,i+5).map(async j=>{
  let status=400;
  if(allowed(j.endpoint)){try{
   const response=await webpush.sendNotification({endpoint:j.endpoint,keys:{p256dh:j.p256dh,auth:j.auth}},JSON.stringify({title:"AW Distribution",body:"Nouvelle commande en ligne à traiter.",tag:"aw-order-"+j.order_id}),{TTL:3600,urgency:"high",timeout:5000,vapidDetails:{subject:url,publicKey:cfg.public_key,privateKey:cfg.private_key}});status=response.statusCode;
  }catch(e){status=Number((e as {statusCode?:number}).statusCode)||503}}
  const ack=await rpc("aw_order_push_ack",{p_id:j.id,p_status:status});
  if(status>=200&&status<300&&ack.ok)accepted++;else failed++;
 }));
 return Response.json({claimed:cfg.jobs.length,accepted,failed});
});
