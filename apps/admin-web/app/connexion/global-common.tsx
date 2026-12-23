"use client";
import {useState,useRef} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import f from "./finance.module.css";
export type GlobalRequest={id:string;action:string;data:Record<string,unknown>};
export async function protectedGlobal(client:SupabaseClient,request:GlobalRequest,password:string){
 const session=await client.auth.getSession();const token=session.data.session?.access_token;if(!token)throw Error("Session expirée");
 const key="aw-global-protected-"+session.data.session!.user.id;const old=sessionStorage.getItem(key);if(old&&JSON.parse(old).id!==request.id)throw Error("Une correction protégée est en attente. Ouvrez Paramètres pour la reprendre.");sessionStorage.setItem(key,JSON.stringify(request));
 const result=await fetch("/api/global-command",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+token},body:JSON.stringify({...request,password})});
 const data=await result.json();if(!result.ok){if(result.status>=400&&result.status<500)sessionStorage.removeItem(key);throw Error(data.error??"Erreur")}sessionStorage.removeItem(key);return data.data
}
export function PasswordConfirm({client,request,lang,title,onDone,onCancel}:{client:SupabaseClient;request:GlobalRequest;lang:"fr"|"ar";title:string;onDone:()=>void;onCancel:()=>void}){
 const [password,setPassword]=useState(""),[error,setError]=useState(""),[busy,setBusy]=useState(false);const lock=useRef(false);
 const t=(a:string,b:string)=>lang==="fr"?a:b;
 return <section className={f.panel}><h3>{title}</h3><small>{t("Cette opération est tracée. Confirmez votre mot de passe de connexion.","هذه العملية مسجلة. أكد كلمة مرور حسابك.")}</small><label>{t("Mot de passe administrateur","كلمة مرور المدير")}<input type="password" autoComplete="current-password" value={password} disabled={busy} onChange={e=>setPassword(e.target.value)}/></label>{error&&<p className={f.error}>{error}</p>}<div className={f.buttons}><button type="button" className={f.secondary} disabled={busy} onClick={onCancel}>{t("Retour","رجوع")}</button><button type="button" className={f.primary} disabled={busy||!password} onClick={async()=>{if(lock.current)return;lock.current=true;setBusy(true);setError("");try{await protectedGlobal(client,request,password);setPassword("");onDone()}catch(e){setPassword("");setError(e instanceof Error?e.message:"Erreur")}finally{lock.current=false;setBusy(false)}}}>{busy?t("Vérification…","جار التحقق…"):t("Confirmer","تأكيد")}</button></div></section>
}
