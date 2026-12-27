import {createClient} from "@supabase/supabase-js";
import {NextResponse} from "next/server";
export const runtime="nodejs";
const answer=(error:string,status:number)=>NextResponse.json({error},{status,headers:{"Cache-Control":"no-store"}});
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,auth=req.headers.get("authorization")??"";
 if(!url||!key||!auth.startsWith("Bearer "))return answer("session",401);
 let body:{user?:unknown;action?:unknown;password?:unknown};
 try{const raw=await req.text();if(raw.length>4096)return answer("invalid",413);body=JSON.parse(raw);if(!body||typeof body!=="object")return answer("invalid",400)}catch{return answer("invalid",400)}
 if(typeof body.user!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.user)||typeof body.action!=="string"||!["disable","enable","delete"].includes(body.action)||typeof body.password!=="string"||!body.password||body.password.length>512)return answer("invalid",400);
 const options={auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false}};
 try{
  const current=createClient(url,key,{...options,global:{headers:{Authorization:auth}}});
  const user=await current.auth.getUser(auth.slice(7));if(user.error||!user.data.user?.email)return answer("session",401);
  const prof=await current.from("profiles").select("role,active").eq("user_id",user.data.user.id).maybeSingle();
  if(prof.error||prof.data?.role!=="admin"||!prof.data.active)return answer("forbidden",403);
  const fresh=createClient(url,key,options);
  const login=await fresh.auth.signInWithPassword({email:user.data.user.email,password:body.password});
  if(login.error||login.data.user?.id!==user.data.user.id||!login.data.session)return answer("password",401);
  try{
   const r=await fresh.rpc("website_admin_account_action",{p_user:body.user,p_action:body.action});
   if(r.error)return answer("operation",400);
   return NextResponse.json({data:r.data},{headers:{"Cache-Control":"no-store"}});
  }finally{await fresh.auth.signOut({scope:"local"}).catch(()=>undefined)}
 }catch{return answer("uncertain",503)}
}
