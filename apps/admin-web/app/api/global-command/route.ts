import {createClient} from "@supabase/supabase-js";
import {NextResponse} from "next/server";
export const runtime="nodejs";
const answer=(message:string,status:number)=>NextResponse.json({error:message},{status,headers:{"Cache-Control":"no-store"}});
export async function POST(req:Request){
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,auth=req.headers.get("authorization")??"";
 if(!url||!key||!auth.startsWith("Bearer "))return answer("Session requise",401);
 let body:{id?:unknown;action?:unknown;data?:unknown;password?:unknown};
 try{const raw=await req.text();if(raw.length>30000)return answer("Requête trop volumineuse",413);body=JSON.parse(raw)}catch{return answer("Requête invalide",400)}
 if(typeof body.id!=="string"||!/^[0-9a-f-]{36}$/i.test(body.id)||!["capital","reverse"].includes(String(body.action))||typeof body.data!=="object"||!body.data||typeof body.password!=="string"||body.password.length<1||body.password.length>512)return answer("Requête invalide",400);
 const options={auth:{autoRefreshToken:false,persistSession:false,detectSessionInUrl:false}};
 const current=createClient(url,key,{...options,global:{headers:{Authorization:auth}}});
 try{
 const user=await current.auth.getUser(auth.slice(7));if(user.error||!user.data.user?.email)return answer("Session expirée",401);
 const prof=await current.from("profiles").select("role,active").eq("user_id",user.data.user.id).maybeSingle();
 if(prof.error||prof.data?.role!=="admin"||!prof.data.active)return answer("Administrateur requis",403);
 const fresh=createClient(url,key,options);
 const login=await fresh.auth.signInWithPassword({email:user.data.user.email,password:body.password});
 if(login.error||login.data.user?.id!==user.data.user.id||!login.data.session)return answer("Mot de passe incorrect ou authentification indisponible",401);
 try{
 const r=await fresh.rpc("aw_global_command",{p_id:body.id,p_action:body.action,p_data:body.data});
 if(r.error)return answer(r.error.message,400);
 return NextResponse.json({data:r.data},{headers:{"Cache-Control":"no-store"}});
 }finally{await fresh.auth.signOut({scope:"local"}).catch(()=>undefined)}
 }catch{return answer("Résultat incertain, réessayez la même opération",503)}
}
