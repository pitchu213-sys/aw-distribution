"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import {normalizePhone,publicMoney,publicWebsiteClient,submitGuestOrder,todayTunis,type DeliveryZone,type OrderReceipt,type OrderRequest} from "./website-data";
import {claimTrackedOrder,customerWebsiteClient,newTrackingToken,readCustomerAccount} from "./customer-data";
type Line={id:string;quantity:number;price:number|null};
export default function GuestCheckout({lang,audience,zones,lines,onSuccess,onBusy}:{lang:"fr"|"ar";audience:"pro"|"home";zones:DeliveryZone[];lines:Line[];onSuccess:(receipt:OrderReceipt)=>void;onBusy:(busy:boolean)=>void}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const [name,setName]=useState(""),[phone,setPhone]=useState(""),[zoneId,setZoneId]=useState(""),[address,setAddress]=useState(""),[notes,setNotes]=useState(""),[date,setDate]=useState(""),[busy,setBusy]=useState(false),[error,setError]=useState("");
 const last=useRef<{payload:string;id:string;token:string}|null>(null),lock=useRef(false);
 const [saved,setSaved]=useState(false);
 useEffect(()=>{let active=true;const c=customerWebsiteClient();if(c)void readCustomerAccount(c).then(p=>{if(active&&p){setName(v=>v||p.name);setPhone(v=>v||p.phone);setAddress(v=>v||p.address);setSaved(true)}}).catch(()=>{});return()=>{active=false}},[]);
 const count=lines.reduce((n,l)=>n+l.quantity,0),zone=zones.find(z=>z.id===zoneId);
 const minimum=zone?(audience==="pro"?zone.min_pro_packs:zone.min_home_packs):1;
 const total=lines.every(l=>l.price!==null)?lines.reduce((sum,l)=>sum+l.quantity*(l.price??0),0):null;
 const today=todayTunis(),maxDate=new Date(Date.parse(today+"T00:00:00Z")+60*86400000).toISOString().slice(0,10);
 const submit=async(e:FormEvent<HTMLFormElement>)=>{
  e.preventDefault();if(lock.current)return;setError("");
  if(!zone||count<minimum||count>10000||lines.length>30||!/^\d{8}$/.test(normalizePhone(phone))||name.trim().length<2||address.trim().length<5){setError("ORDER_INVALID");return}
  const payload:Omit<OrderRequest,"p_request_id">={p_name:name.trim(),p_phone:normalizePhone(phone),p_audience:audience,p_zone_id:zone.id,p_address:address.trim(),p_notes:notes.trim(),p_requested_date:date||null,p_items:lines.map(l=>({id:l.id,quantity:l.quantity}))};
  const key=JSON.stringify(payload);
  if(last.current?.payload!==key)last.current={payload:key,id:crypto.randomUUID(),token:newTrackingToken()};
  const client=publicWebsiteClient();if(!client){setError("ORDER_ERROR");return}
  lock.current=true;setBusy(true);onBusy(true);
  try{const result=await submitGuestOrder(client,{...payload,p_request_id:last.current.id},last.current.token);const account=customerWebsiteClient();if(account&&saved){try{result.claimed=await claimTrackedOrder(account,last.current.token)}catch{result.claimed=false}}onSuccess(result)}
  catch(e){const msg=e instanceof Error?e.message:"";setError(["ORDER_DISABLED","ORDER_PROFILE","ORDER_ZONE","ORDER_RATE","ORDER_PRODUCT","ORDER_MINIMUM","ORDER_DATE","ORDER_INVALID"].includes(msg)?msg:"ORDER_ERROR")}
  finally{lock.current=false;setBusy(false);onBusy(false)}
 };
 const errors:Record<string,string>={ORDER_DISABLED:t("Les commandes en ligne sont suspendues.","الطلبات الإلكترونية متوقفة."),ORDER_PROFILE:t("Ce profil n'est pas disponible.","نوع الحريف غير متاح."),ORDER_ZONE:t("Cette zone n'est plus desservie. Actualisez la page.","المنطقة لم تعد مشمولة. حدّث الصفحة."),ORDER_RATE:t("Trop de demandes. Réessayez plus tard ou contactez-nous.","طلبات كثيرة. أعد المحاولة لاحقاً أو تواصل معنا."),ORDER_PRODUCT:t("Un produit n'est plus publié. Actualisez le catalogue.","منتج لم يعد منشوراً. حدّث الكتالوج."),ORDER_MINIMUM:t("Le minimum de commande n'est pas atteint.","لم يصل الطلب إلى الحد الأدنى."),ORDER_DATE:t("Choisissez une date valide.","اختر تاريخاً صالحاً."),ORDER_INVALID:t("Vérifiez les informations et les quantités.","تحقق من المعلومات والكميات."),ORDER_ERROR:t("La réception n'a pas été confirmée. Réessayez sans modifier votre demande.","لم يتأكد استلام الطلب. أعد المحاولة دون تغيير الطلب.")};
 return <form className="aw-guest-form" onSubmit={submit}>
  {saved&&<p className="aw-order-ok">{t("Vos coordonnées enregistrées sont préremplies.","تم ملء معلوماتك المحفوظة مسبقاً.")}</p>}
  <div className="aw-checkout-summary"><div><span>{t("Livraison","التوصيل")}</span><strong>{t("Gratuite","مجاني")}</strong></div><div><span>{t("Estimation (packs)","المجموع التقديري")}</span><strong>{total===null?t("À confirmer","للتأكيد"):publicMoney(total)}</strong></div></div>
  <label className="aw-field">{audience==="pro"?t("Nom / commerce","الاسم / المحل"):t("Nom complet","الاسم الكامل")}<input autoComplete="name" required minLength={2} maxLength={100} value={name} onChange={e=>setName(e.target.value)} disabled={busy}/></label>
  <label className="aw-field">{t("Téléphone tunisien","رقم الهاتف التونسي")}<input type="tel" autoComplete="tel" placeholder="29 000 000" required maxLength={20} value={phone} onChange={e=>setPhone(e.target.value)} disabled={busy}/></label>
  <label className="aw-field">{t("Zone de livraison","منطقة التوصيل")}<select required value={zoneId} onChange={e=>setZoneId(e.target.value)} disabled={busy}><option value="">{t("Choisir une zone","اختر المنطقة")}</option>{zones.map(z=><option key={z.id} value={z.id}>{t(z.name_fr,z.name_ar)}</option>)}</select></label>
  {!zones.length&&<p className="aw-order-warning">{t("Aucune zone disponible actuellement. Contactez-nous.","لا توجد منطقة متاحة حالياً. تواصل معنا.")}</p>}
  {zone&&<p className={count<minimum?"aw-order-warning":"aw-order-ok"}>{t("Minimum","الحد الأدنى")}: {minimum} {t("packs","باك")}{count<minimum?" · "+t("Ajoutez "+(minimum-count)+" packs","أضف "+(minimum-count)+" باك"):""}</p>}
  <label className="aw-field">{t("Adresse de livraison","عنوان التوصيل")}<textarea required minLength={5} maxLength={300} rows={2} autoComplete="street-address" value={address} onChange={e=>setAddress(e.target.value)} disabled={busy}/></label>
  <label className="aw-field">{t("Date souhaitée (facultative)","التاريخ المرغوب (اختياري)")}<input type="date" value={date} min={today} max={maxDate} onChange={e=>setDate(e.target.value)} disabled={busy}/></label><small>{t("Sans date : au plus tôt. Le créneau sera confirmé par AW Distribution.","بدون تاريخ: في أقرب وقت. يتم تأكيد الموعد من الشركة.")}</small>
  <label className="aw-field">{t("Précisions (facultatif)","ملاحظات (اختياري)")}<textarea maxLength={500} rows={2} value={notes} onChange={e=>setNotes(e.target.value)} disabled={busy}/></label>
  <p className="aw-order-privacy">{t("Vos coordonnées servent uniquement à traiter votre demande et vous contacter pour confirmation. Aucun paiement ni réservation automatique.","تُستعمل بيانات الاتصال لمعالجة طلبك والتواصل معك للتأكيد. لا يوجد دفع أو حجز آلي.")}</p>
  {error&&<p role="alert" className="aw-order-warning">{errors[error]??errors.ORDER_ERROR}</p>}
  <button className="aw-btn aw-btn-dark" type="submit" disabled={busy||!zone||count<minimum||count>10000||lines.length>30}>{busy?t("Envoi en cours…","جارٍ الإرسال…"):t("Envoyer ma demande","إرسال طلبي")} ↗</button>
 </form>
}
