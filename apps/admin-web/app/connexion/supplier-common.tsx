"use client";
import {useState,useRef} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {formatMoney} from "@aw/shared";
import f from "./finance.module.css";
export type Lang="fr"|"ar";
export type Terms={discount_millimes:number;vat_millimes:number;stamp_millimes:number;due_date:string|null;has_photo?:boolean;photo?:string|null};
export type Payment={id:string;amount_millimes:number;method:"cash"|"transfer"|"cheque"|"historical";status:"pending"|"cleared"|"rejected";payment_date:string;reference:string;cheque_date:string|null;cheque_due:string|null;note:string;review_note:string|null;has_photo:boolean;reversed?:boolean};
export type ReceiptLine={id:string;product_name:string;product_brand:string;product_code:string;size_ml:number;bottles_per_pack:number;packs:number;cost_basis:"pack"|"bottle";unit_cost_millimes:number;amount_millimes:number;lot_number:number|null};
export type SupplierInvoice=Terms&{id:string;supplier_id:string;supplier_name:string;reference:string;invoice_date:string;received_on:string;status:string;version:number;gross_millimes:number;regularized:boolean;total_millimes:number;paid_millimes:number;pending_millimes:number;payments:Payment[];lines?:ReceiptLine[];received_by?:string};
export type PaymentInput={amount_millimes:number;method:"cash"|"transfer"|"cheque";reference:string;cheque_date:string|null;cheque_due:string|null;note:string;photo:string|null};
export const emptyTerms=():Terms=>({discount_millimes:0,vat_millimes:0,stamp_millimes:0,due_date:null,photo:null});
export const today=()=>new Intl.DateTimeFormat("sv-SE",{timeZone:"Africa/Tunis",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
export const money=(n:number)=>Number.isSafeInteger(n)?formatMoney(n):"—";
export const amountText=(n:number)=>(n/1000).toFixed(3);
export function parseAmount(v:string):number|null{const m=v.trim().replace(",",".");if(!/^\d{1,12}(?:\.\d{1,3})?$/.test(m))return null;const [a,b=""]=m.split(".");const n=Number(BigInt(a)*1000n+BigInt(b.padEnd(3,"0")));return Number.isSafeInteger(n)?n:null}
export function due(i:SupplierInvoice){return i.regularized?Math.max(0,i.total_millimes-i.paid_millimes):null}
export function available(i:SupplierInvoice){return Math.max(0,(due(i)??0)-i.pending_millimes)}
export async function compressDocument(file:File){
 if(!["image/jpeg","image/png","image/webp"].includes(file.type)||file.size>20*1024*1024)throw Error("Photo JPEG, PNG ou WebP (20 Mo maximum)");
 const u=URL.createObjectURL(file);try{const im=new Image();im.src=u;await im.decode();const c=document.createElement("canvas");const sc=Math.min(1,1900/Math.max(im.width,im.height));c.width=Math.max(1,Math.round(im.width*sc));c.height=Math.max(1,Math.round(im.height*sc));const x=c.getContext("2d");if(!x)throw Error("Photo");x.fillStyle="white";x.fillRect(0,0,c.width,c.height);x.drawImage(im,0,0,c.width,c.height);for(const q of [.86,.72,.58,.45,.32]){const v=c.toDataURL("image/jpeg",q);if(v.length<=900000)return v}throw Error("Photo trop volumineuse")}finally{URL.revokeObjectURL(u)}
}
export async function showSupplierPhoto(client:SupabaseClient,id:string,payment=false){
 const r=await client.rpc("aw_supplier_photo",{p_id:id,p_payment:payment});
 if(r.error||!r.data||!/^data:image\/(jpeg|webp);base64,/.test(r.data))throw Error("Document indisponible");
 return r.data as string;
}
type Command={rpc:"aw_supplier_command"|"aw_finance_command";args:{p_id:string;p_action:string;p_data:Record<string,unknown>}};
const storageKey="aw-supplier-pending-v1";
async function pendingKey(client:SupabaseClient){const r=await client.auth.getSession();const id=r.data.session?.user.id;if(!id)throw Error("Session expirée");return storageKey+"-"+id}
export async function supplierCommand(client:SupabaseClient,action:string,data:Record<string,unknown>,rpc:Command["rpc"]="aw_supplier_command"){
 const key=await pendingKey(client);if(sessionStorage.getItem(key))throw Error("Demande précédente en attente — utilisez Réessayer");
 const command:Command={rpc,args:{p_id:crypto.randomUUID(),p_action:action,p_data:data}};
 sessionStorage.setItem(key,JSON.stringify(command));return runPending(client,key,command)
}
async function runPending(client:SupabaseClient,key:string,cmd:Command){
 const r=await client.rpc(cmd.rpc,cmd.args);
 if(r.error){if(/^(22|23|40|42)/.test(r.error.code??""))sessionStorage.removeItem(key);throw Error(r.error.message)}
 sessionStorage.removeItem(key);return r.data
}
export function RetrySupplier({client,onChanged,lang}:{client:SupabaseClient;onChanged:()=>void;lang:Lang}){const [busy,setBusy]=useState(false),[msg,setMsg]=useState("");return <details className={f.panel}><summary>{lang==="fr"?"Demande interrompue ?":"طلب غير مؤكد؟"}</summary><small>{lang==="fr"?"Relance exactement la même demande enregistrée sur ce téléphone.":"أعد نفس الطلب المحفوظ على الهاتف دون تكرار العملية."}</small><button className={f.secondary} disabled={busy} onClick={async()=>{setBusy(true);setMsg("");try{const key=await pendingKey(client);const raw=sessionStorage.getItem(key);if(!raw){setMsg(lang==="fr"?"Aucune demande en attente.":"لا يوجد طلب معلق.");return}await runPending(client,key,JSON.parse(raw));setMsg(lang==="fr"?"Demande confirmée.":"تم تأكيد الطلب.");onChanged()}catch(e){setMsg(e instanceof Error?e.message:"Erreur")}finally{setBusy(false)}}}>{lang==="fr"?"Réessayer":"إعادة المحاولة"}</button>{msg&&<small>{msg}</small>}</details>}
export function DocumentPicker({label,onChange,value,lang}:{label:string;value:string|null|undefined;onChange:(v:string|null)=>void;lang:Lang}){const [busy,setBusy]=useState(false),[error,setError]=useState("");return <div><label>{label}<input type="file" accept="image/jpeg,image/png,image/webp" disabled={busy} onChange={async e=>{const file=e.target.files?.[0];if(!file)return;setBusy(true);setError("");try{onChange(await compressDocument(file))}catch(e){setError(e instanceof Error?e.message:"Photo invalide")}finally{setBusy(false)}}}/></label>{busy&&<small>Compression…</small>}{error&&<small className={f.error}>{error}</small>}{value&&<div><img className={f.thumb} src={value} alt={label}/><button type="button" className={f.secondary} onClick={()=>onChange(null)}>{lang==="fr"?"Retirer":"إزالة"}</button></div>}</div>}
export function PaymentForm({client,lang,maximum,cash,allowZero=false,onSubmit,onCancel}:{client:SupabaseClient;lang:Lang;maximum:number;cash:number;allowZero?:boolean;onSubmit:(p:PaymentInput)=>Promise<void>;onCancel:()=>void}){
 const t=(a:string,b:string)=>lang==="fr"?a:b;
 const [method,setMethod]=useState<"cash"|"transfer"|"cheque">("cash"),[mode,setMode]=useState<"credit"|"full"|"partial">(allowZero?"credit":"partial"),[amount,setAmount]=useState(allowZero?"0":amountText(maximum));
 const [ref,setRef]=useState(""),[date,setDate]=useState(today()),[deadline,setDeadline]=useState(today()),[note,setNote]=useState(""),[photo,setPhoto]=useState<string|null>(null),[busy,setBusy]=useState(false),[error,setError]=useState(""),[verify,setVerify]=useState(false);
 const lock=useRef(false),v=mode==="credit"?0:mode==="full"?maximum:parseAmount(amount);
 const valid=v!==null&&v>=0&&(allowZero||v>0)&&v<=maximum&&(mode==="credit"||v>0)&&(v===0||method!=="cheque"||!!ref.trim()&&!!date&&!!deadline&&deadline>=date&&date<=today());
 const pay=async()=>{if(!valid||v===null||busy||lock.current)return;if(!verify){setVerify(true);return}lock.current=true;setBusy(true);setError("");try{await onSubmit({amount_millimes:v,method,reference:ref,cheque_date:method==="cheque"&&v>0?date:null,cheque_due:method==="cheque"&&v>0?deadline:null,note,photo})}catch(e){setError(e instanceof Error?e.message:"Erreur");setVerify(false)}finally{lock.current=false;setBusy(false)}};
 return <section className={f.panel}><h3>{allowZero?t("Règlement à la réception","الخلاص عند الاستلام"):t("Régler la facture","خلاص الفاتورة")}</h3><div className={f.line}><span>{t("Montant disponible à régler","المبلغ الممكن خلاصه")}</span><b>{money(maximum)}</b></div>
 <label>{t("Règlement","الخلاص")}<select value={mode} disabled={busy||verify} onChange={e=>setMode(e.target.value as typeof mode)}>{allowZero&&<option value="credit">{t("À crédit – aucun paiement","بالدين دون خلاص")}</option>}<option value="full">{t("Total","كلي")}</option><option value="partial">{t("Partiel","جزئي")}</option></select></label>
 {mode!=="credit"&&<><label>{t("Mode","طريقة الدفع")}<select value={method} disabled={busy||verify} onChange={e=>setMethod(e.target.value as typeof method)}><option value="cash">{t("Espèces","نقداً")}</option><option value="transfer">{t("Virement bancaire","تحويل بنكي")}</option><option value="cheque">{t("Chèque","شيك")}</option></select></label>{mode==="partial"&&<label>{t("Montant (DT)","المبلغ")}<input inputMode="decimal" disabled={busy||verify} value={amount} onChange={e=>setAmount(e.target.value)}/></label>}
 {method!=="cash"&&<label>{method==="cheque"?t("N° chèque","رقم الشيك"):t("Référence bancaire (facultatif)","مرجع التحويل (اختياري)")}<input maxLength={120} disabled={busy||verify} value={ref} onChange={e=>setRef(e.target.value)}/></label>}
 {method==="cheque"&&<><div className={f.dates}><label>{t("Date du chèque","تاريخ الشيك")}<input type="date" value={date} max={today()} disabled={busy||verify} onChange={e=>setDate(e.target.value)}/></label><label>{t("Échéance du chèque","موعد الصرف")}<input type="date" min={date} value={deadline} disabled={busy||verify} onChange={e=>setDeadline(e.target.value)}/></label></div><small>{t("Le chèque réserve ce montant, mais ne solde pas la facture avant confirmation.","الشيك يحجز المبلغ دون خلاص نهائي حتى تأكيد الصرف.")}</small></>}
 <div className={f.line}><span>{t("Liquidité disponible","السيولة المتاحة")}</span><b>{money(cash)}</b></div>{v!==null&&v>0&&v>cash&&<div className={f.alert}>{t("Liquidité insuffisante. Enregistrez un apport réel dans Paramètres > Capital.","السيولة غير كافية. أضف رأس مال فعلياً من الإعدادات.")}</div>}
 <label>{t("Note (facultative)","ملاحظة")}<textarea value={note} disabled={busy||verify} maxLength={500} onChange={e=>setNote(e.target.value)}/></label>{!verify&&<DocumentPicker label={t("Justificatif (facultatif)","وصل (اختياري)")} value={photo} onChange={setPhoto} lang={lang}/>}</>}
 {error&&<p className={f.error}>{error}</p>}{verify&&<div className={f.alert}>{t("Confirmez le montant : ","أكد المبلغ: ")}{money(v??0)}</div>}<div className={f.buttons}><button type="button" className={f.secondary} disabled={busy} onClick={verify?()=>setVerify(false):onCancel}>{t("Retour","رجوع")}</button><button type="button" className={f.primary} disabled={busy||!valid||(v??0)>0&&(v??0)>cash} onClick={()=>void pay()}>{verify?t("Confirmer","تأكيد"):t("Vérifier","مراجعة")}</button></div>
 </section>
}
