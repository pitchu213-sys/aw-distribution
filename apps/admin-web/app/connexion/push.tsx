"use client";
import {useEffect,useState} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import Icon from "./driver-icons";
import f from "./finance.module.css";
const worker="/aw-sw.js";
function supported(){return typeof window!=="undefined"&&"serviceWorker" in navigator&&"PushManager" in window&&"Notification" in window}
function bytes(s:string){return Uint8Array.from(atob(s.replace(/-/g,"+").replace(/_/g,"/").padEnd(Math.ceil(s.length/4)*4,"=")),c=>c.charCodeAt(0))}
export async function disablePush(client:SupabaseClient){
 if(!supported())return;
 const reg=await navigator.serviceWorker.getRegistration("/");
 const sub=await reg?.pushManager.getSubscription();
 if(sub){try{await client.rpc("aw_push_subscription",{p_endpoint:sub.endpoint,p_key:null,p_auth:null,p_enabled:false})}finally{await sub.unsubscribe()}}
}
export default function PushSettings({client,lang}:{client:SupabaseClient;lang:"fr"|"ar"}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const [state,setState]=useState<"checking"|"unsupported"|"off"|"on"|"denied">("checking"),[busy,setBusy]=useState(false),[error,setError]=useState("");
 useEffect(()=>{let live=true;(async()=>{if(!supported()){if(live)setState("unsupported");return}try{const reg=await navigator.serviceWorker.getRegistration("/");if(reg)void reg.update().catch(()=>{});const sub=await reg?.pushManager.getSubscription();const check=sub?await client.rpc("aw_push_status",{p_endpoint:sub.endpoint}):null;if(live)setState(Notification.permission==="denied"?"denied":sub&&check?.data===true?"on":"off")}catch{if(live)setState("off")}})();return()=>{live=false}},[client]);
 async function toggle(){
  if(busy||!supported())return;setBusy(true);setError("");
  try{
   if(state==="on"){await disablePush(client);setState("off");return}
   const permission=await Notification.requestPermission();
   if(permission!=="granted"){setState(permission==="denied"?"denied":"off");return}
   const key=await client.rpc("aw_push_key");if(key.error||!key.data)throw Error("notConfigured");
   const reg=await navigator.serviceWorker.register(worker,{scope:"/"});
   await navigator.serviceWorker.ready;
   let sub=await reg.pushManager.getSubscription();
   const keyBytes=bytes(key.data);
   if(sub&&sub.options.applicationServerKey&&Array.from(new Uint8Array(sub.options.applicationServerKey)).join(",")!==Array.from(keyBytes).join(",")){await sub.unsubscribe();sub=null}
   if(!sub)sub=await reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:keyBytes});
   const s=sub.toJSON();
   const r=await client.rpc("aw_push_subscription",{p_endpoint:sub.endpoint,p_key:s.keys?.p256dh,p_auth:s.keys?.auth,p_enabled:true});
   if(r.error||r.data!==true){await sub.unsubscribe();throw Error("save")}
   setState("on");
  }catch(e){setError(e instanceof Error&&e.message==="notConfigured"?t("Service d’envoi non configuré.","خدمة الإرسال غير مهيأة."):t("Activation impossible. Vérifiez les autorisations du téléphone.","تعذر التفعيل. تحقق من أذونات الهاتف."))}
  finally{setBusy(false)}
 }
 return <div className={f.panel}><div className={f.entryHead}><div><h3>{t("Notifications téléphone","إشعارات الهاتف")}</h3><small>{t("Nouvelles commandes pour les administrateurs ; rappels d’échéances selon votre compte.","الطلبيات الجديدة للمدير، وتذكير بالآجال حسب الحساب.")}</small></div><Icon name="bell"/></div>{state==="unsupported"?<small>{t("Notifications en arrière-plan indisponibles dans cette application. Ouvrez AW Distribution dans Chrome et activez les notifications avec votre compte administrateur.","الإشعارات في الخلفية غير متاحة في هذا التطبيق. افتح AW Distribution في Chrome وفعّل التنبيهات بحساب المدير.")}</small>:state==="denied"?<small>{t("Autorisation bloquée. Autorisez les notifications dans les paramètres du navigateur.","الإذن محظور. فعّل الإشعارات من إعدادات المتصفح.")}</small>:<button className={state==="on"?f.secondary:f.primary} disabled={busy||state==="checking"} onClick={()=>void toggle()}>{state==="on"?t("Désactiver sur cet appareil","إيقاف على هذا الهاتف"):t("Activer les notifications","تفعيل الإشعارات")}</button>}{state==="on"&&<span className={f.good}>{t("Abonnement de cet appareil actif","اشتراك هذا الهاتف نشط")}</span>}{error&&<p className={f.error}>{error}</p>}</div>
}
