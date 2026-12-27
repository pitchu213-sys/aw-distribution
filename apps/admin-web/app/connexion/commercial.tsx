"use client";
import {useCallback,useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {formatMoney} from "@aw/shared";
import {packPrice} from "./catalogue";
import s from "./catalogue.module.css";
import c from "./commercial.module.css";

type Lang="fr"|"ar";
type Tier="normal"|"offer1"|"offer2";
type Customer={id:string;name:string;phone:string;address:string;fiscal_id:string;debt_millimes:number};
type Product={id:string;code:string;brand:string;name:string;packs:number;normal:number|null;offer1:number|null;offer2:number|null};
type Allocation={lot_id:string;lot_number:number;designation:string;sold:number;remaining:number;unit_millimes:number};
type Sale={id:string;number:number;customer_id:string;customer_name:string;location_id:string;location_name:string;created_at:string;status:"confirmed"|"cancelled";cancel_reason:string|null;total_millimes:number;initial_paid_millimes:number;net_millimes:number;paid_millimes:number;debt_millimes:number;can_void:boolean;margin_millimes:number|null;lines:{product_id:string;designation:string;packs:number;tier:Tier;unit_millimes:number}[];allocations:Allocation[];returns:{id:string;kind:string;amount_millimes:number;refund_millimes:number;note:string;created_at:string}[]};
type Overview={admin:boolean;location_id:string;location_name:string;customers:Customer[];products:Product[];sales:Sale[];cash:{location_id:string;name:string;net_millimes:number}[];receipts:{request_id:string;kind:string;location_name:string;actor_name:string;customer_name:string;customer_id:string;amount_millimes:number;created_at:string}[]};
type DraftLine={key:string;product:string;qty:string;tier:Tier};
type Request={id:string;action:"customer"|"sale"|"collect"|"return"|"void";data:Record<string,unknown>};
type Confirmation={request:Request;text:string;amount?:number;refund?:number};
type ReturnDraft={sale:Sale;mode:"return"|"void";note:string;lines:Record<string,{packs:string;damaged:string}>};
const emptyLine=():DraftLine=>({key:crypto.randomUUID(),product:"",qty:"1",tier:"normal"});
const int=(str:string)=>/^\d{1,6}$/.test(str)?Number(str):NaN;
const fmt=(n:number)=>Number.isSafeInteger(n)?formatMoney(n):"—";
const newCustomer=()=>({name:"",phone:"",address:"",fiscal_id:""});
type CustomerDraft=ReturnType<typeof newCustomer>;
export default function Commercial({client,userId,lang,initialTab="sale",initialCustomer="",historyOnly=false,onDocument,embedded=false,initialDebtOnly=false,truckScope}:{client:SupabaseClient;userId:string;lang:Lang;initialTab?:"sale"|"customers"|"history"|"cash";initialCustomer?:string;historyOnly?:boolean;onDocument?:(id:string)=>void;embedded?:boolean;initialDebtOnly?:boolean;truckScope?:string}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const [data,setData]=useState<Overview|null>(null),[loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState(""),[notice,setNotice]=useState("");
 const [tab,setTab]=useState<"sale"|"customers"|"history"|"cash">(initialTab),[chosen,setChosen]=useState(""),[filter,setFilter]=useState(initialCustomer),[search,setSearch]=useState("");
 const [draft,setDraft]=useState<DraftLine[]>([]),[payMode,setPayMode]=useState<"cash"|"credit"|"partial">("cash"),[pay,setPay]=useState("");
 const [debtOnly,setDebtOnly]=useState(initialDebtOnly);
 const [customerForm,setCustomerForm]=useState<CustomerDraft|null>(null),[collection,setCollection]=useState<Customer|null>(null),[collectAmount,setCollectAmount]=useState("");
 const [openId,setOpenId]=useState<string|null>(null),[returnForm,setReturnForm]=useState<ReturnDraft|null>(null);
 const [confirmation,setConfirmation]=useState<Confirmation|null>(null),[pending,setPending]=useState<Request|null>(null);
 const confirmationRef=useRef<HTMLDivElement>(null);
 const seq=useRef(0),alive=useRef(true),running=useRef(false),filterRef=useRef(initialCustomer),pendingKey="aw-commercial-pending-"+userId;
 const load=useCallback(async(customerFilter=filterRef.current)=>{
  const gen=++seq.current;setLoading(true);try{
   const r=await (truckScope?client.rpc("aw_admin_truck_commercial_overview",{p_location:truckScope,p_customer:customerFilter||null}):client.rpc("aw_commercial_overview",{p_customer:customerFilter||null}));
   if(!alive.current||gen!==seq.current)return;
   if(r.error||!r.data){setData(null);setError("load");return}
   setData(r.data as Overview);
  }catch{if(alive.current&&gen===seq.current){setData(null);setError("load")}}
  finally{if(alive.current&&gen===seq.current)setLoading(false)}
 },[client,truckScope]);
 useEffect(()=>{alive.current=true;try{const raw=sessionStorage.getItem(pendingKey);if(raw){const op=JSON.parse(raw) as Request;if(op.id&&op.action&&op.data)setPending(op)}}catch{};setDraft([emptyLine()]);void load();return()=>{alive.current=false;seq.current++}},[load,pendingKey]);
 useEffect(()=>{if(confirmation)confirmationRef.current?.scrollIntoView({behavior:"instant",block:"center"})},[confirmation]);
 const changeFilter=(value:string)=>{filterRef.current=value;setFilter(value);setOpenId(null);setReturnForm(null);void load(value)};
 const resetSale=()=>{setDraft([emptyLine()]);setPay("");setPayMode("cash")};
 const send=async(op:Request)=>{
  if(running.current)return;running.current=true;setBusy(true);setError("");setNotice("");setConfirmation(null);
  try{sessionStorage.setItem(pendingKey,JSON.stringify(op))}catch{setError("storage");setBusy(false);running.current=false;return}
  setPending(op);
  try{
   const r=await client.rpc("aw_commercial_command",{p_id:op.id,p_action:op.action,p_data:op.data});
   if(!alive.current)return;
   if(r.error){
    const known=["22023","22003","22P02","23505","40001","42501","P0002"].includes(r.error.code);
    if(known){sessionStorage.removeItem(pendingKey);setPending(null);setError(r.error.code==="23505"?"duplicate":r.error.code==="40001"?"conflict":r.error.code==="42501"?"forbidden":"invalid");await load()}
    else setError("unknown");return;
   }
   if(!r.data){setError("unknown");return}
   sessionStorage.removeItem(pendingKey);setPending(null);setNotice(op.action);
   if(op.action==="customer"){setCustomerForm(null);setChosen(op.id);setSearch("")}
   if(op.action==="sale"){resetSale();setOpenId(op.id)}
   if(op.action==="collect"){setCollection(null);setCollectAmount("")}
   if(op.action==="return"||op.action==="void"){setReturnForm(null)}
   await load();
  }catch{if(alive.current)setError("unknown")}
  finally{running.current=false;if(alive.current)setBusy(false)}
 };
 const ready=!!data&&!loading&&!busy&&!pending&&!confirmation;
 const request=(action:Request["action"],payload:Record<string,unknown>,text:string,amount?:number,refund?:number)=>{if(ready)setConfirmation({request:{id:crypto.randomUUID(),action,data:truckScope?{...payload,truck_mode_location_id:truckScope}:payload},text,amount,refund})};
 const customers=data?.customers??[],products=data?.products??[],customer=customers.find(x=>x.id===chosen);
 const matches=(x:Customer)=>[x.name,x.phone,x.address,x.fiscal_id].join(" ").toLowerCase().includes(search.trim().toLowerCase());
 const tierName=(tier:Tier)=>tier==="normal"?t("Normal","عادي"):tier==="offer1"?t("Offre 1","عرض 1"):t("Offre 2","عرض 2");
 const estimate=draft.map(l=>{const p=products.find(p=>p.id===l.product),qty=int(l.qty),price=p?.[l.tier]??null;return {product_id:l.product,packs:qty,tier:l.tier,unit_millimes:price,valid:!!p&&p.normal!==null&&price!==null&&Number.isInteger(qty)&&qty>0&&qty<=100000&&qty<=p.packs&&Number.isSafeInteger(qty*price),amount:price!==null&&Number.isSafeInteger(qty*price)?qty*price:0}});
 const total=estimate.reduce((x,l)=>x+l.amount,0);
 const paid=payMode==="cash"?total:payMode==="credit"?0:packPrice(pay);
 const validSale=!!customer&&estimate.length>0&&estimate.every(l=>l.valid)&&new Set(draft.map(l=>l.product)).size===draft.length&&Number.isSafeInteger(total)&&total>0&&paid!==null&&paid>=0&&paid<=total&&(payMode!=="partial"||(paid>0&&paid<total));
 const setLine=(key:string,patch:Partial<DraftLine>)=>setDraft(v=>v.map(l=>l.key===key?{...l,...patch}:l));
 const submitSale=(e:FormEvent)=>{e.preventDefault();if(!validSale||!data)return;request("sale",{location_id:data.location_id,customer_id:chosen,paid_millimes:paid,lines:estimate.map(({product_id,packs,tier,unit_millimes})=>({product_id,packs,tier,unit_millimes}))},t("Confirmer la vente et la sortie définitive du stock ?","تأكيد البيع وخصم البضاعة من المخزون؟"),total)};
 const saveCustomer=(e:FormEvent)=>{e.preventDefault();if(customerForm?.name.trim())request("customer",customerForm,t("Créer ce client dans le fichier commun ?","إضافة هذا الحريف إلى القائمة المشتركة؟"))};
 const returnSale=data?.sales.find(x=>x.id===returnForm?.sale.id)??returnForm?.sale;
 const returnedLines=returnForm&&returnSale?(returnForm.mode==="void"?returnSale.allocations.filter(a=>a.remaining>0).map(a=>({lot_id:a.lot_id,packs:a.remaining,damaged_packs:0,unit:a.unit_millimes,available:a.remaining})):returnSale.allocations.map(a=>({lot_id:a.lot_id,packs:int(returnForm.lines[a.lot_id]?.packs||"0"),damaged_packs:int(returnForm.lines[a.lot_id]?.damaged||"0"),unit:a.unit_millimes,available:a.remaining}))):[];
 const returnTotal=returnedLines.reduce((sum,l)=>sum+l.packs*l.unit,0);
 const refund=returnSale?Math.max(0,returnSale.paid_millimes-(returnSale.net_millimes-returnTotal)):0;
 const returnValid=!!returnForm&&!!returnSale&&returnForm.note.trim().length>0&&returnedLines.every(l=>Number.isInteger(l.packs)&&Number.isInteger(l.damaged_packs)&&l.packs>=0&&l.packs<=l.available&&l.damaged_packs>=0&&l.damaged_packs<=l.packs)&&Number.isSafeInteger(returnTotal)&&(returnForm.mode==="void"?returnTotal===returnSale.net_millimes:returnTotal>0&&returnTotal<=returnSale.net_millimes)&&refund<=(data?.cash.find(a=>a.location_id===data.location_id)?.net_millimes??0);
 const errorText=error==="load"?t("Impossible de charger les données commerciales.","تعذر تحميل بيانات البيع."):error==="duplicate"?t("Client identique déjà enregistré. Sélectionnez sa fiche.","حريف مطابق مسجل مسبقًا. اختر سجله."):error==="conflict"?t("Le tarif, le stock ou le remboursement a changé. Vérifiez les données actualisées.","تغير السعر أو المخزون أو مبلغ الاسترجاع. تحقق من البيانات المحدثة."):error==="forbidden"?t("Opération non autorisée pour ce compte. Contactez le responsable.","العملية غير مسموحة لهذا الحساب. اتصل بالمدير."):error==="invalid"?t("Opération refusée : vérifiez la quantité, le paiement, le solde ou la caisse.","العملية مرفوضة: تحقق من الكمية والدفع والدين والصندوق."):error==="storage"?t("Impossible de sécuriser la demande sur cet appareil. Aucun envoi.","تعذر حفظ الطلب على الجهاز؛ لم يتم إرساله."):t("Résultat non confirmé. Réessayez exactement la demande enregistrée, sans recréer une vente.","لم يتأكد الحفظ. أعد إرسال الطلب المحفوظ نفسه دون إنشاء عملية جديدة.");
 const date=(v:string)=>new Date(v).toLocaleString(lang==="ar"?"ar-TN":"fr-TN",{timeZone:"Africa/Tunis",dateStyle:"short",timeStyle:"short"});
 const switchTab=(v:typeof tab)=>{setTab(v);setSearch("");setCustomerForm(null);setReturnForm(null);setCollection(null);setOpenId(null)};
 const selectCustomer=(id:string)=>{setChosen(id);setCustomerForm(null)};
 const customerFields=customerForm&&<form className={s.form} onSubmit={saveCustomer}><h3>{t("Nouveau client","حريف جديد")}</h3><div className={s.fields}>
  {([["name",t("Nom / Raison sociale","الاسم / المحل"),120],["phone",t("Téléphone","الهاتف"),40],["address",t("Adresse","العنوان"),300],["fiscal_id",t("Matricule fiscal (facultatif)","المعرف الجبائي (اختياري)"),60]] as const).map(([key,label,max])=><label key={key} className={s.field}><span>{label}{key==="name"?" *":""}</span><input value={customerForm[key]} maxLength={max} required={key==="name"} inputMode={key==="phone"?"tel":"text"} onChange={e=>setCustomerForm(d=>d?{...d,[key]:e.target.value}:null)} disabled={!ready}/></label>)}
 </div>{customerForm.name.trim()&&customers.some(x=>x.name.toLowerCase().includes(customerForm.name.trim().toLowerCase()))&&<div className={s.notice}>{t("Client similaire trouvé : vérifiez avant de créer.","يوجد حريف مشابه، تحقق قبل الإضافة.")} {customers.filter(x=>x.name.toLowerCase().includes(customerForm.name.trim().toLowerCase())).slice(0,3).map(x=><button key={x.id} type="button" className={s.secondary} onClick={()=>selectCustomer(x.id)}>{x.name} {x.phone}</button>)}</div>}
 <div className={s.actions}><button className={s.primary} disabled={!ready||!customerForm.name.trim()}>{t("Enregistrer","حفظ")}</button><button type="button" className={s.secondary} onClick={()=>setCustomerForm(null)} disabled={busy}>{t("Fermer","إغلاق")}</button></div></form>;
 return <section className={s.catalogue}>
 <div className={s.head}><div><h2>{tab==="customers"?t("Clients","الحرفاء"):tab==="history"?t("Factures & retours","الفواتير والمرتجعات"):tab==="cash"?t("Journal des encaissements","سجل المقبوضات"):data?.admin?t("Vente passage","بيع من المستودع"):t("Ventes","المبيعات")}</h2><p>{data?.location_name??t("Espace commercial","الفضاء التجاري")}</p></div><button className={s.secondary} disabled={busy||loading} onClick={()=>{setError("");void load()}}>{t("Actualiser","تحديث")}</button></div>
 {!embedded&&<div className={c.tabs}>{([["sale",t("Vendre","بيع")],["customers",t("Clients","الحرفاء")],["history",t("Historique","السجل")],["cash",t("Caisse","الصندوق")]] as const).filter(([key])=>!historyOnly||key==="history"||key==="cash").map(([key,label])=><button key={key} aria-pressed={tab===key} className={tab===key?c.active:c.tab} disabled={busy||!!confirmation||!!pending} onClick={()=>switchTab(key)}>{label}</button>)}</div>}
 {embedded&&tab!==initialTab&&<button className={s.secondary} disabled={busy||!!confirmation||!!pending} onClick={()=>switchTab(initialTab)}>{t("Retour à la liste","العودة للقائمة")}</button>}
 {error&&<div role="alert" className={s.error}>{errorText}</div>}
 {notice&&<div role="status" className={s.success}>{notice==="customer"?t("Client enregistré.","تم تسجيل الحريف."):notice==="sale"?t("Vente confirmée. Stock et compte mis à jour.","تأكد البيع وتم تحديث المخزون والحساب."):notice==="collect"?t("Encaissement enregistré.","تم تسجيل التسديد."):t("Correction enregistrée. Historique conservé.","تم تسجيل التصحيح مع حفظ التاريخ.")}</div>}
 {pending&&<div className={c.confirm} role="alert"><strong>{t("Demande en attente de confirmation","طلب ينتظر التأكيد")}</strong><p>{t("Une nouvelle opération pourrait créer un doublon. Réessayez la demande sauvegardée.","قد تنشئ عملية جديدة تكرارًا. أعد إرسال الطلب المحفوظ.")} · {pending.id.slice(0,8)}</p><button className={s.primary} disabled={busy} onClick={()=>void send(pending)}>{t("Réessayer la même demande","إعادة نفس الطلب")}</button></div>}
 {confirmation&&<div ref={confirmationRef} className={c.confirm} role="dialog" aria-label={t("Confirmation","تأكيد")}><strong>{confirmation.text}</strong>{confirmation.amount!==undefined&&<p>{t("Montant","المبلغ")}: <b>{fmt(confirmation.amount)}</b></p>}{confirmation.refund!==undefined&&<p>{t("Remboursement en espèces à effectuer","المبلغ الواجب إرجاعه نقدًا")}: <b>{fmt(confirmation.refund)}</b></p>}<div className={s.actions}><button className={s.primary} disabled={busy} onClick={()=>void send(confirmation.request)}>{t("Confirmer","تأكيد")}</button><button className={s.secondary} disabled={busy} onClick={()=>setConfirmation(null)}>{t("Retour","رجوع")}</button></div></div>}
 {loading&&<p className={s.empty}>{t("Chargement…","جارٍ التحميل…")}</p>}
 {data&&<>
 {tab==="sale"&&<>
  <div className={c.sectionHead}><h3>{t("Client","الحريف")}</h3><button className={s.secondary} disabled={!ready} onClick={()=>setCustomerForm(newCustomer())}>{t("+ Nouveau client","+ حريف جديد")}</button></div>
  {customerFields}
  <form onSubmit={submitSale} className={c.saleForm}>
   <label className={s.field}><span>{t("Rechercher un client","ابحث عن حريف")}</span><input value={search} onChange={e=>setSearch(e.target.value)} placeholder={t("Nom ou téléphone","الاسم أو الهاتف")} disabled={!ready}/></label>
   <label className={s.field}><span>{t("Client enregistré","الحريف المسجل")}</span><select value={chosen} onChange={e=>selectCustomer(e.target.value)} disabled={!ready} required><option value="">{t("Choisir…","اختر…")}</option>{customers.filter(x=>x.id===chosen||matches(x)).map(x=><option key={x.id} value={x.id}>{x.name}{x.phone?" · "+x.phone:""}</option>)}</select></label>
   {customer&&<div className={c.debt}><span>{t("Dette actuelle (tous emplacements)","الدين الحالي (جميع المواقع)")}</span><strong>{fmt(customer.debt_millimes)}</strong></div>}
   <h3>{t("Articles","المنتجات")}</h3>
   {draft.map((l,i)=>{const p=products.find(x=>x.id===l.product);return <div className={c.line} key={l.key}><div className={c.sectionHead}><strong>{t("Article","منتج")} {i+1}</strong>{draft.length>1&&<button type="button" className={s.secondary} disabled={!ready} onClick={()=>setDraft(v=>v.filter(x=>x.key!==l.key))}>{t("Retirer","إزالة")}</button>}</div>
    <label className={s.field}><span>{t("Produit","المنتج")}</span><select value={l.product} required disabled={!ready} onChange={e=>setLine(l.key,{product:e.target.value,tier:"normal"})}><option value="">{t("Choisir…","اختر…")}</option>{products.filter(x=>x.id===l.product||!draft.some(y=>y.product===x.id)).map(x=><option key={x.id} value={x.id}>{x.brand} · {x.name} · {x.packs} packs</option>)}</select></label>
    {p&&<small>{t("Disponible","المتوفر")}: {p.packs} packs {p.normal===null&&t(" · Prix normal à confirmer"," · السعر العادي بحاجة إلى تأكيد")}</small>}
    <label className={s.field}><span>{t("Quantité (packs entiers)","الكمية (حزم كاملة)")}</span><input inputMode="numeric" value={l.qty} maxLength={6} required disabled={!ready} onChange={e=>setLine(l.key,{qty:e.target.value})}/></label>
    <div className={c.tariffs}>{(["normal","offer1","offer2"] as Tier[]).map(k=><button key={k} type="button" className={l.tier===k?c.selected:c.tariff} disabled={!ready||p?.[k]==null||p.normal===null} aria-pressed={l.tier===k} onClick={()=>setLine(l.key,{tier:k})}><span>{tierName(k)}</span><strong>{p?.[k]!=null?fmt(p[k]!):"—"}</strong></button>)}</div>
    <div className={c.sumRow}><span>{t("Montant","المبلغ")}</span><strong>{fmt(estimate[i].amount)}</strong></div>
   </div>})}
   <button type="button" className={s.secondary} disabled={!ready||draft.length>=100} onClick={()=>setDraft(v=>[...v,emptyLine()])}>{t("+ Article","+ منتج")}</button>
   <h3>{t("Mode de paiement","طريقة الدفع")}</h3>
   <div className={c.tariffs}>{([["cash",t("Comptant","نقدًا")],["credit",t("À crédit","بالأجل")],["partial",t("Partiel","جزئي")]] as const).map(([k,label])=><button key={k} type="button" disabled={!ready} aria-pressed={payMode===k} className={payMode===k?c.selected:c.tariff} onClick={()=>setPayMode(k)}>{label}</button>)}</div>
   {payMode==="partial"&&<label className={s.field}><span>{t("Montant encaissé (DT)","المبلغ المقبوض (د.ت)")}</span><input required inputMode="decimal" value={pay} onChange={e=>setPay(e.target.value)} disabled={!ready}/></label>}
   <div className={c.total}><span>{t("Total vente","مجموع البيع")}</span><strong>{fmt(total)}</strong><div className={c.sumRow}><span>{t("Encaissé","المقبوض")}</span><b>{fmt(paid??0)}</b></div><div className={c.sumRow}><span>{t("Dette après vente","الدين بعد البيع")}</span><b>{fmt((customer?.debt_millimes??0)+total-(paid??0))}</b></div></div>
   <button className={s.primary} disabled={!ready||!validSale}>{t("Valider la vente","تأكيد البيع")}</button>
  </form>
 </>}
 {tab==="customers"&&<>
  <div className={c.sectionHead}><h3>{t("Clients partagés","الحرفاء المشتركون")}</h3><button className={s.primary} disabled={!ready} onClick={()=>setCustomerForm(newCustomer())}>{t("+ Client","+ حريف")}</button></div>
  {customerFields}
  {collection&&<form className={s.form} onSubmit={e=>{e.preventDefault();const amount=packPrice(collectAmount);if(amount&&amount<=(customers.find(x=>x.id===collection.id)?.debt_millimes??0))request("collect",{location_id:data.location_id,customer_id:collection.id,paid_millimes:amount},t("Confirmer cet encaissement d’une ancienne dette ?","تأكيد قبض هذا المبلغ من الدين السابق؟"),amount)}}><h3>{t("Encaissement","تحصيل الدين")} · {collection.name}</h3><span>{t("Dette","الدين")}: {fmt(customers.find(x=>x.id===collection.id)?.debt_millimes??collection.debt_millimes)}</span><label className={s.field}><span>{t("Montant reçu (DT)","المبلغ المستلم (د.ت)")}</span><input inputMode="decimal" required value={collectAmount} onChange={e=>setCollectAmount(e.target.value)} disabled={!ready}/></label><div className={s.actions}><button className={s.primary} disabled={!ready||!packPrice(collectAmount)||packPrice(collectAmount)!>(customers.find(x=>x.id===collection.id)?.debt_millimes??0)}>{t("Encaisser","قبض المبلغ")}</button><button type="button" className={s.secondary} onClick={()=>setCollection(null)}>{t("Fermer","إغلاق")}</button></div></form>}
  <label className={s.field}><span>{t("Rechercher","بحث")}</span><input value={search} onChange={e=>setSearch(e.target.value)}/></label>
  <label><input type="checkbox" checked={debtOnly} onChange={e=>setDebtOnly(e.target.checked)}/> {t("Clients avec impayés seulement","الحرفاء المدينون فقط")}</label>
  {customers.filter(c=>matches(c)&&(!debtOnly||c.debt_millimes>0)).length===0&&<p className={s.empty}>{t("Aucun client.","لا يوجد حرفاء.")}</p>}
  {customers.filter(c=>matches(c)&&(!debtOnly||c.debt_millimes>0)).map(x=><article className={c.entry} key={x.id}><div className={c.sectionHead}><strong>{x.name}</strong><b className={c.debtText}>{fmt(x.debt_millimes)}</b></div><small>{[x.phone,x.address,x.fiscal_id].filter(Boolean).join(" · ")}</small><div className={s.actions}><button className={s.secondary} disabled={!ready} onClick={()=>{setChosen(x.id);switchTab("sale")}}>{t("Vendre","بيع")}</button><button className={s.primary} disabled={!ready||x.debt_millimes<=0} onClick={()=>{setCollection(x);setCollectAmount("");setCustomerForm(null)}}>{t("Encaisser","تحصيل")}</button><button className={s.secondary} disabled={!ready} onClick={()=>{switchTab("history");changeFilter(x.id)}}>{t("Historique","السجل")}</button></div></article>)}
 </>}
 {tab==="history"&&<>
  <label className={s.field}><span>{t("Filtrer par client","تصفية حسب الحريف")}</span><select value={filter} onChange={e=>changeFilter(e.target.value)} disabled={!ready}><option value="">{t("Tous les clients","كل الحرفاء")}</option>{customers.map(x=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
  <p className={s.notice}>{t("Références internes de test · facture A4 à venir. Au plus 300 ventes récentes par filtre.","مراجع داخلية للاختبار · الفاتورة A4 لاحقًا. أحدث 300 عملية لكل تصفية.")}</p>
  {data.sales.length===0&&<p className={s.empty}>{t("Aucune vente.","لا توجد مبيعات.")}</p>}
  {data.sales.map(v=><article className={c.entry} key={v.id}><div className={c.sectionHead}><strong>V-{String(v.number).padStart(6,"0")} · {v.customer_name}</strong><span className={v.status==="cancelled"?s.inactive:s.badge}>{v.status==="cancelled"?t("Annulée","ملغاة"):t("Confirmée","مؤكدة")}</span></div><small>{v.location_name} · {date(v.created_at)}</small><div className={c.sumRow}><span>{t("Net / reste","الصافي / المتبقي")}</span><b>{fmt(v.net_millimes)} / {fmt(v.debt_millimes)}</b></div>
   <button className={s.secondary} type="button" disabled={busy||!!confirmation||!!pending} onClick={()=>{setOpenId(openId===v.id?null:v.id);setReturnForm(null)}}>{openId===v.id?t("Fermer","إغلاق"):t("Détails","التفاصيل")}</button>
   {openId===v.id&&<div className={c.detail}><div className={c.sumRow}><span>{t("Total initial","الإجمالي الأصلي")}</span><strong>{fmt(v.total_millimes)}</strong></div><div className={c.sumRow}><span>{t("Payé net","صافي المدفوع")}</span><strong>{fmt(v.paid_millimes)}</strong></div>{v.margin_millimes!==null&&<div className={c.sumRow}><span>{t("Marge brute (hors frais)","الهامش الخام دون المصاريف")}</span><strong>{fmt(v.margin_millimes)}</strong></div>}{v.lines.map(l=><div className={c.sumRow} key={l.product_id}><span>{l.designation} · {tierName(l.tier)}</span><b>{l.packs} × {fmt(l.unit_millimes)}</b></div>)}{v.allocations.map(a=><small key={a.lot_id}>LOT-{a.lot_number} · {a.designation} · {a.remaining}/{a.sold} packs</small>)}{v.returns.map(r=><div className={c.returnRecord} key={r.id}><b>{r.kind==="void"?t("Annulation","إلغاء"):t("Retour","مرتجع")} · {fmt(r.amount_millimes)}</b><small>{r.note} · {date(r.created_at)} · {t("Remboursement","استرجاع نقدي")} {fmt(r.refund_millimes)}</small></div>)}{v.cancel_reason&&<small>{t("Motif","السبب")}: {v.cancel_reason}</small>}
   {onDocument&&<button className={s.secondary} disabled={!ready} onClick={()=>onDocument(v.id)}>{t("Voir la facture d’origine","عرض الفاتورة الأصلية")}</button>}{v.status==="confirmed"&&<div className={s.actions}><button className={s.secondary} disabled={!ready||!v.allocations.some(a=>a.remaining>0)} onClick={()=>setReturnForm({sale:v,mode:"return",note:"",lines:{}})}>{t("Retour client","مرتجع حريف")}</button><button className={s.secondary} disabled={!ready||!v.can_void} onClick={()=>setReturnForm({sale:v,mode:"void",note:"",lines:{}})}>{t("Annuler la vente","إلغاء البيع")}</button></div>}
   {v.status==="confirmed"&&!v.can_void&&<small>{t("Annulation réservée à l’administrateur (retour ou règlement lié).","الإلغاء للمدير لوجود مرتجع أو تسديد مرتبط.")}</small>}
   {returnForm?.sale.id===v.id&&returnSale&&<form className={s.form} onSubmit={e=>{e.preventDefault();if(returnValid)request(returnForm.mode,{sale_id:v.id,note:returnForm.note.trim(),refund_millimes:refund,...(returnForm.mode==="return"?{lines:returnedLines.filter(l=>l.packs>0).map(({lot_id,packs,damaged_packs})=>({lot_id,packs,damaged_packs}))}:{})},t("Confirmez la récupération physique des marchandises et le remboursement indiqué.","أكد استرجاع البضاعة فعليًا ودفع مبلغ الاسترجاع المبين."),returnTotal,refund)}}>
    <h3>{returnForm.mode==="void"?t("Annulation avec récupération du restant","إلغاء مع استرجاع الباقي"):t("Retour par lot d’origine","إرجاع حسب الدفعة الأصلية")}</h3><p>{t("Stock de retour","مخزون المرتجع")}: {v.location_name} · {t("Caisse du remboursement","صندوق الاسترجاع")}: {data.location_name}</p>
    {returnForm.mode==="return"&&returnSale.allocations.filter(a=>a.remaining>0).map(a=><div className={c.line} key={a.lot_id}><strong>LOT-{a.lot_number} · {a.designation}</strong><small>{t("Maximum","الحد الأقصى")}: {a.remaining} packs · {fmt(a.unit_millimes)}</small><div className={s.fields}>{([["packs",t("Qté retournée","الكمية المرجعة")],["damaged",t("Dont abîmée","منها تالف")]] as const).map(([k,label])=><label className={s.field} key={k}><span>{label}</span><input inputMode="numeric" value={returnForm.lines[a.lot_id]?.[k]??""} maxLength={6} disabled={!ready} onChange={e=>setReturnForm(f=>f?{...f,lines:{...f.lines,[a.lot_id]:{...(f.lines[a.lot_id]??{packs:"",damaged:""}),[k]:e.target.value}}}:null)}/></label>)}</div></div>)}
    <label className={s.field}><span>{t("Motif obligatoire","السبب إجباري")}</span><input value={returnForm.note} maxLength={300} required disabled={!ready} onChange={e=>setReturnForm(f=>f?{...f,note:e.target.value}:null)}/></label>
    <div className={c.sumRow}><span>{t("Avoir interne","تخفيض قيمة البيع")}</span><strong>{fmt(returnTotal)}</strong></div><div className={c.sumRow}><span>{t("Remboursement espèces","المال الواجب إرجاعه")}</span><strong>{fmt(refund)}</strong></div>
    {refund>(data.cash.find(a=>a.location_id===data.location_id)?.net_millimes??0)&&<p className={s.error}>{t("Caisse insuffisante. Contactez l’administrateur.","الصندوق غير كافٍ. اتصل بالمدير.")}</p>}
    <div className={s.actions}><button className={s.primary} disabled={!ready||!returnValid}>{t("Préparer la confirmation","مراجعة التأكيد")}</button><button type="button" className={s.secondary} onClick={()=>setReturnForm(null)}>{t("Fermer","إغلاق")}</button></div>
   </form>}
   </div>}
  </article>)}
 </>}
 {tab==="cash"&&<>
  <p className={s.notice}>{t("Historique des encaissements et remboursements. Les soldes disponibles sont dans Finances.","سجل المقبوضات والاسترجاعات. الأرصدة المتاحة في قسم المالية.")}</p>{!embedded&&<div className={c.cashGrid}>{data.cash.map(x=><div className={c.debt} key={x.location_id}><span>{x.name}</span><strong>{fmt(x.net_millimes)}</strong></div>)}</div>}
  <label className={s.field}><span>{t("Filtrer par client","تصفية حسب الحريف")}</span><select value={filter} onChange={e=>changeFilter(e.target.value)} disabled={!ready}><option value="">{t("Tous les clients","كل الحرفاء")}</option>{customers.map(x=><option value={x.id} key={x.id}>{x.name}</option>)}</select></label>
  {data.receipts.length===0&&<p className={s.empty}>{t("Aucun encaissement.","لا توجد مقبوضات.")}</p>}
  {data.receipts.map(r=><article className={c.entry} key={r.request_id+"-"+r.kind}><div className={c.sectionHead}><strong>{r.customer_name}</strong><b className={r.amount_millimes<0?c.debtText:c.positive}>{fmt(r.amount_millimes)}</b></div><small>{({sale_payment:t("Paiement vente","دفع بيع"),collection:t("Ancienne dette","دين سابق"),refund:t("Remboursement retour","استرجاع مرتجع"),void_refund:t("Remboursement annulation","استرجاع إلغاء")} as Record<string,string>)[r.kind]} · {r.location_name} · {r.actor_name}</small><small>{date(r.created_at)} · {r.request_id.slice(0,8)}</small></article>)}
 </>}
 </>}
 </section>
}
