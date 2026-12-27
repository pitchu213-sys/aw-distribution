"use client";
import {useEffect,useRef,useState,useCallback,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {formatMoney} from "@aw/shared";
import {packPrice} from "./catalogue";
import Icon from "./driver-icons";
import f from "./finance.module.css";
type Lang="fr"|"ar";
export type FundRequest={cash_session_id?:string|null;id:string;location_id:string;location_name:string;amount_millimes:number;status:"pending"|"approved"|"rejected";source:"request"|"direct";note:string;review_note:string|null;created_at:string;reviewed_at:string|null};
export type FundOverview={cash_session_id?:string|null;funded_session_millimes?:number|null;central_available_millimes:number|null;funded_today_millimes:number|null;requests:FundRequest[];pending_count:number};
type Command={id:string;action:"request"|"direct"|"approve"|"reject";data:{cash_session_id?:string|null;location_id:string;amount_millimes?:number;fund_id?:string;note:string};truckName:string};
const money=(n:number|null)=>n!==null&&Number.isSafeInteger(n)?formatMoney(n):"—";
export default function TruckFunds({client,lang,userId,locationId,locationName,manager,closed,sessionId,disabled,onChanged,onPending}:{client:SupabaseClient;lang:Lang;userId:string;locationId:string;locationName:string;manager:boolean;closed:boolean;sessionId:string|null;disabled:boolean;onChanged:()=>void;onPending:(value:boolean)=>void}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar,key="aw-fund-pending-"+userId;
 const [data,setData]=useState<FundOverview|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState(""),[success,setSuccess]=useState("");
 const [amount,setAmount]=useState(""),[note,setNote]=useState(""),[show,setShow]=useState(false),[reject,setReject]=useState<FundRequest|null>(null),[reason,setReason]=useState("");
 const [confirm,setConfirm]=useState<Command|null>(null),[pending,setPending]=useState<Command|null>(null),[busy,setBusy]=useState(false);
 const lock=useRef(false),seq=useRef(0),lastFunded=useRef<number|null>(null),lastSession=useRef<string|null|undefined>(undefined),changeRef=useRef(onChanged);
 useEffect(()=>{changeRef.current=onChanged},[onChanged]);
 const load=useCallback(async()=>{const n=++seq.current;setLoading(true);try{const r=await client.rpc("aw_truck_fund_overview",{p_location:locationId});if(n!==seq.current)return;if(r.error||!r.data)throw Error(r.error?.message??"Erreur");const next=r.data as FundOverview;const previous=lastFunded.current,previousSession=lastSession.current;lastFunded.current=next.funded_today_millimes;lastSession.current=next.cash_session_id;setData(next);if(!lock.current&&((previous!==null&&previous!==next.funded_today_millimes)||(previousSession!==undefined&&previousSession!==next.cash_session_id)))changeRef.current()}catch(e){if(n===seq.current){setData(null);setError(e instanceof Error?e.message:"Erreur")}}finally{if(n===seq.current)setLoading(false)}},[client,locationId,sessionId]);
 useEffect(()=>{lastFunded.current=null;lastSession.current=undefined;setData(null);setShow(false);setConfirm(null);setReject(null);setError("");setSuccess("");setAmount("");setNote("");void load();return()=>{seq.current++}},[load]);
 useEffect(()=>{try{const r=sessionStorage.getItem(key);if(r){setPending(JSON.parse(r));onPending(true)}}catch{}},[key,onPending]);
 useEffect(()=>{const tick=()=>{if(document.visibilityState==="visible"&&!lock.current)void load()};const interval=setInterval(tick,20000);document.addEventListener("visibilitychange",tick);return()=>{clearInterval(interval);document.removeEventListener("visibilitychange",tick)}},[load]);
 const value=packPrice(amount);
 const blocked=disabled||busy||!!pending||!!confirm;
 const begin=(action:Command["action"],fund?:FundRequest)=>{
  if(blocked||(!fund&&(value===null||value<=0||value>999999999999)))return;
  setError("");setConfirm({id:crypto.randomUUID(),action,truckName:locationName,data:{location_id:locationId,cash_session_id:sessionId,note:action==="reject"?reason.trim():fund?"":note.trim(),...(fund?{fund_id:fund.id,amount_millimes:fund.amount_millimes}:{amount_millimes:value!})}});
 };
 const send=async(r:Command)=>{
  if(lock.current)return;lock.current=true;setBusy(true);setError("");setSuccess("");setConfirm(null);
  try{sessionStorage.setItem(key,JSON.stringify(r));setPending(r);onPending(true)}catch{setError(t("Stockage de session indisponible.","تعذر حفظ الطلب مؤقتاً."));setBusy(false);lock.current=false;return}
  try{
   const res=await client.rpc("aw_truck_fund_command",{p_id:r.id,p_action:r.action,p_data:r.data});
   if(res.error){if(/^(22|23|40|42)/.test(res.error.code??"")){sessionStorage.removeItem(key);setPending(null);onPending(false);setError(res.error.message);await load();return}throw Error(res.error.message)}
   sessionStorage.removeItem(key);setPending(null);onPending(false);setShow(false);setReject(null);setAmount("");setNote("");setReason("");
   setSuccess(r.action==="request"?t("Demande envoyée au responsable. Aucun crédit avant validation.","تم إرسال الطلب إلى المدير. لن يضاف المبلغ إلا بعد المصادقة."):r.action==="reject"?t("Demande refusée.","تم رفض الطلب."):t("Transfert de caisse enregistré.","تم تسجيل تحويل الصندوق."));
   await load();onChanged();
  }catch{setError(t("Résultat incertain. Réessayez la même opération, sans doublon.","النتيجة غير مؤكدة. أعد نفس العملية دون تكرار التسجيل."))}
  finally{lock.current=false;setBusy(false)}
 };
 const status=(r:FundRequest)=>r.status==="approved"?t("Versé","تم التحويل"):r.status==="rejected"?t("Refusé","مرفوض"):t("En attente","بانتظار المصادقة");
 const actionLabel=(r:Command)=>r.action==="request"?t("Envoyer la demande","إرسال الطلب"):r.action==="reject"?t("Refuser la demande","رفض الطلب"):t("Confirmer le transfert","تأكيد التحويل");
 const submit=(e:FormEvent)=>{e.preventDefault();begin(manager?"direct":"request")};
 const list=data?.requests??[],waiting=list.filter(x=>x.status==="pending"),history=list.filter(x=>x.status!=="pending");
 const renderRequest=(r:FundRequest)=><article key={r.id} className={f.entry}><div className={f.entryHead}><div><b>{money(r.amount_millimes)}</b><small className={f.sub}>{new Date(r.created_at).toLocaleString(lang==="fr"?"fr-TN":"ar-TN",{timeZone:"Africa/Tunis",dateStyle:"short",timeStyle:"short"})} · {r.source==="direct"?t("Versement direct","تمويل مباشر"):t("Demande chauffeur","طلب سائق")}</small></div><span className={r.status==="approved"?f.good:r.status==="rejected"?f.bad:f.warn}>{status(r)}</span></div>{r.note&&<p>{r.note}</p>}{r.review_note&&<small>{r.review_note}</small>}{manager&&r.status==="pending"&&<div className={f.buttons}><button className={f.secondary} disabled={blocked} onClick={()=>{setReject(r);setReason("");setShow(false)}}>{t("Refuser","رفض")}</button><button className={f.primary} disabled={blocked||closed||!data||r.cash_session_id!==sessionId||r.amount_millimes>(data.central_available_millimes??-1)} onClick={()=>begin("approve",r)}>{t("Valider & verser","مصادقة وتحويل")}</button></div>}</article>;
 return <section className={f.panel} aria-label={t("Fond de caisse","تمويل الصندوق")}><div className={f.entryHead}><div><h3 style={{marginBottom:4}}><Icon name="wallet" size={19}/> {t("Fond de caisse","تمويل الصندوق")}</h3><small>{t("Avance pour carburant et frais de tournée","سلفة للوقود ومصاريف الجولة")}</small></div><button className={f.iconBtn} disabled={loading||busy} onClick={()=>void load()} aria-label={t("Actualiser","تحديث")}><Icon name="refresh"/></button></div>
 <div className={f.fundSummary}><span>{t("Fonds reçus dans cette session","التمويل المستلم في هذه الجلسة")}</span><strong>{money(data?.funded_session_millimes??null)}</strong>{manager&&<small>{t("Caisse centrale disponible : ","السيولة الرئيسية المتاحة: ")}{money(data?.central_available_millimes??null)}</small>}</div>
 {loading&&!data&&<small>{t("Chargement…","جار التحميل…")}</small>}
 {error&&<p className={f.error} role="alert">{error}</p>}{success&&<p className={f.success} role="status">{success}</p>}
 {pending&&<div className={f.alert}><strong>{pending.truckName} · {money(pending.data.amount_millimes??null)}</strong><p>{t("Opération en attente de confirmation.","عملية بانتظار التأكيد.")}</p><button className={f.primary} disabled={busy} onClick={()=>void send(pending)}>{t("Réessayer","إعادة المحاولة")}</button></div>}
 {closed&&<small>{t("Ouvrez une nouvelle session pour verser ou demander un fond de caisse.","افتح جلسة جديدة لتحويل أو طلب تمويل الصندوق.")}</small>}
 {!show&&<button className={f.primary} disabled={blocked||closed||!data} onClick={()=>{setShow(true);setReject(null);setError("")}}><Icon name="plus"/>{manager?t("Verser un fond de caisse","تحويل تمويل للصندوق"):t("Demander un fond de caisse","طلب تمويل الصندوق")}</button>}
 {show&&<form className={f.fundForm} onSubmit={submit}><label>{t("Montant (DT)","المبلغ (د.ت)")}<input required inputMode="decimal" placeholder="0.000" value={amount} onChange={e=>setAmount(e.target.value)}/></label><label>{t("Motif (facultatif)","السبب (اختياري)")}<textarea maxLength={500} value={note} onChange={e=>setNote(e.target.value)} placeholder={t("Carburant, frais de tournée…","وقود، مصاريف الجولة…")}/></label><div className={f.buttons}><button type="button" className={f.secondary} onClick={()=>setShow(false)} disabled={blocked}>{t("Annuler","إلغاء")}</button><button className={f.primary} disabled={blocked||closed||value===null||value<=0||value>999999999999||(manager&&value>(data?.central_available_millimes??-1))}>{t("Vérifier","مراجعة")}</button></div></form>}
 {waiting.length>0&&<><h4>{t("Demandes en attente","الطلبات المنتظرة")} ({data?.pending_count??waiting.length})</h4>{waiting.map(renderRequest)}</>}
 {history.length>0&&<details><summary>{t("Historique des fonds de caisse","سجل تمويل الصندوق")}</summary>{history.map(renderRequest)}</details>}
 {reject&&<div className={f.overlay}><form className={f.sheet} onSubmit={e=>{e.preventDefault();if(reason.trim())begin("reject",reject)}}><h3>{t("Refuser la demande","رفض الطلب")}</h3><p>{money(reject.amount_millimes)}</p><label>{t("Motif obligatoire","السبب إجباري")}<textarea required maxLength={500} value={reason} onChange={e=>setReason(e.target.value)}/></label><div className={f.buttons}><button type="button" className={f.secondary} onClick={()=>setReject(null)}>{t("Annuler","إلغاء")}</button><button className={f.primary} disabled={blocked||!reason.trim()}>{t("Vérifier","مراجعة")}</button></div></form></div>}
 {confirm&&<div className={f.overlay}><div className={f.sheet} role="dialog" aria-modal="true"><h3>{actionLabel(confirm)} ?</h3><strong>{confirm.truckName} · {money(confirm.data.amount_millimes??null)}</strong><p>{confirm.action==="request"?t("Le solde ne change pas avant validation.","لن يتغير الرصيد قبل المصادقة."):confirm.action==="reject"?t("Aucun mouvement de caisse.","لن تحدث حركة مالية."):t("Confirmez uniquement la remise effective des espèces. Le montant sera débité de la caisse centrale et crédité au camion.","أكد فقط تسليم المبلغ فعلياً. سيخصم من السيولة الرئيسية ويضاف إلى صندوق الشاحنة.")}</p><div className={f.buttons}><button className={f.secondary} onClick={()=>setConfirm(null)}>{t("Retour","رجوع")}</button><button className={f.primary} disabled={busy} onClick={()=>void send(confirm)}>{t("Confirmer","تأكيد")}</button></div></div></div>}
 </section>
}
