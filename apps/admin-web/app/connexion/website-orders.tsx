"use client";
import {useCallback,useEffect,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {publicMoney,formatVolume,zoneColumns,settingsColumns,type DeliveryZone,type SiteSettings} from "../site/website-data";
import type {Lang} from "./workspace-data";
import Icon from "./driver-icons";
import s from "./website.module.css";

type ZoneDraft=Omit<DeliveryZone,"id">&{id?:string};
type Line={brand:string;name:string;size_ml:number;bottles_per_pack:number;quantity:number;price_millimes:number|null};
type Order={id:string;reference:string;created_at:string;status:"pending";customer_name:string;phone:string;audience:"pro"|"home";zone_fr:string;zone_ar:string;address:string;notes:string;requested_date:string|null;total_packs:number;indicative_total_millimes:number|null;website_order_items:Line[]};
const blank=():ZoneDraft=>({name_fr:"",name_ar:"",min_pro_packs:1,min_home_packs:1,active:true});
const columns="id,reference,created_at,status,customer_name,phone,audience,zone_fr,zone_ar,address,notes,requested_date,total_packs,indicative_total_millimes,website_order_items(brand,name,size_ml,bottles_per_pack,quantity,price_millimes)";
export default function WebsiteOrders({client,lang,tab,initialOrder}:{client:SupabaseClient;lang:Lang;tab:"webZones"|"webOrders";initialOrder?:string}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const [zones,setZones]=useState<DeliveryZone[]>([]),[settings,setSettings]=useState<SiteSettings|null>(null),[draft,setDraft]=useState<ZoneDraft|null>(null);
 const [orders,setOrders]=useState<Order[]>([]),[selected,setSelected]=useState<Order|null>(null),[query,setQuery]=useState(""),[mode,setMode]=useState<"list"|"kanban">("list"),[zoneFilter,setZoneFilter]=useState("");
 const [openedInitial,setOpenedInitial]=useState(false);
 const [loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState(false),[notice,setNotice]=useState("");
 const load=useCallback(async()=>{
  setLoading(true);setError(false);
  try{
   if(tab==="webZones"){const [a,b]=await Promise.all([client.from("website_delivery_zones").select(zoneColumns).order("name_fr"),client.from("website_settings").select(settingsColumns).eq("id",1).single()]);
    if(a.error||b.error)throw Error("load");setZones(a.data as DeliveryZone[]);setSettings(b.data as unknown as SiteSettings);
   }else{const r=await client.from("website_orders").select(columns).order("created_at",{ascending:false}).limit(200);if(r.error)throw r.error;setOrders(r.data as unknown as Order[])}
  }catch{setError(true)}finally{setLoading(false)}
 },[client,tab]);
 useEffect(()=>{void load();if(tab!=="webOrders")return;const timer=setInterval(()=>{if(document.visibilityState==="visible")void load()},30000);return()=>clearInterval(timer)},[load,tab]);
 useEffect(()=>{if(initialOrder&&!openedInitial&&orders.length){const order=orders.find(o=>o.id===initialOrder);if(order){setSelected(order);setOpenedInitial(true)}}},[initialOrder,orders,openedInitial]);
 const write=async(work:()=>Promise<void>)=>{if(busy||loading)return;setBusy(true);setError(false);setNotice("");try{await work();setNotice(t("Enregistré.","تم الحفظ."));await load()}catch{setError(true)}finally{setBusy(false)}};
 const save=(event:FormEvent<HTMLFormElement>)=>{event.preventDefault();if(!draft)return;const {id,...values}=draft;
  if(!values.name_fr.trim()||!values.name_ar.trim()||!Number.isInteger(values.min_pro_packs)||!Number.isInteger(values.min_home_packs)||values.min_pro_packs<1||values.min_home_packs<1||values.min_pro_packs>10000||values.min_home_packs>10000){setError(true);return}
  if(!window.confirm(t("Enregistrer cette zone et ses conditions de livraison ?","حفظ المنطقة وشروط التوصيل؟")))return;
  void write(async()=>{const data={...values,name_fr:values.name_fr.trim(),name_ar:values.name_ar.trim()};const r=id?await client.from("website_delivery_zones").update(data).eq("id",id).select("id"):await client.from("website_delivery_zones").insert(data).select("id");if(r.error||r.data?.length!==1)throw Error("save");setDraft(null)})
 };
 const toggleOrders=()=>{if(!settings)return;const value=!settings.orders_enabled;if(value&&(!settings.catalogue_live||!zones.some(z=>z.active))){setNotice(t("Activez le catalogue réel et au moins une zone.","فعّل الكتالوج الحقيقي ومنطقة واحدة على الأقل."));return}if(!window.confirm(value?t("Ouvrir les commandes en ligne aux clients ?","فتح الطلبات الإلكترونية للحرفاء؟"):t("Suspendre les nouvelles commandes ?","إيقاف استقبال الطلبات الجديدة؟")))return;
 void write(async()=>{const r=await client.from("website_settings").update({orders_enabled:value}).eq("id",1).select("id");if(r.error||r.data?.length!==1)throw Error("save")})};
 const filtered=orders.filter(o=>(o.reference+" "+o.customer_name+" "+o.phone+" "+o.zone_fr+" "+o.zone_ar).toLowerCase().includes(query.trim().toLowerCase())&&(!zoneFilter||o.zone_fr===zoneFilter));
 const zoneName=(o:Order)=>lang==="fr"?o.zone_fr:o.zone_ar;
 const date=(o:Order)=>new Intl.DateTimeFormat(lang==="fr"?"fr-TN":"ar-TN",{dateStyle:"short",timeStyle:"short",timeZone:"Africa/Tunis"}).format(new Date(o.created_at));
 return <section className={s.wrap}>
 <header className={s.header}><div><span className={s.eyebrow}><Icon name={tab==="webZones"?"truck":"cart"} size={17}/> {t("Site web","الموقع الإلكتروني")}</span><h2>{tab==="webZones"?t("Zones de livraison","مناطق التوصيل"):t("Commandes en ligne","الطلبات الإلكترونية")}</h2></div><button className={s.outline} onClick={()=>void load()} disabled={busy||loading}><Icon name="refresh" size={16}/>{t("Actualiser","تحديث")}</button></header>
 {error&&<p className={s.error} role="alert">{t("Opération non confirmée. Actualisez et vérifiez les données.","لم تتأكد العملية. حدّث وتحقق من المعطيات.")}</p>}
 {notice&&<p className={s.note} role="status">{notice}</p>}
 {tab==="webZones"?<>
   <div className={s.form}><div className={s.bar}><span className={s.badge} data-live={settings?.orders_enabled===true}>{settings?.orders_enabled?t("Commandes ouvertes","الطلبات مفعّلة"):t("Commandes suspendues","الطلبات متوقفة")}</span><button type="button" className={s.primary} disabled={loading||busy||!settings} onClick={toggleOrders}>{settings?.orders_enabled?t("Suspendre","إيقاف"):t("Activer les commandes","تفعيل الطلبات")}</button></div><p className={s.note}>{t("Livraison gratuite uniquement dans les zones actives. Minimum calculé en packs, séparément pour professionnels et particuliers. Un minimum de 1 autorise un seul pack.","التوصيل مجاني فقط للمناطق النشطة. الحد الأدنى بالباكات مستقل للمهنيين والأفراد. حد أدنى 1 يسمح بباك واحد.")}</p></div>
   <button className={s.primary} disabled={loading||busy||error} onClick={()=>setDraft(blank())}>{t("+ Nouvelle zone","+ منطقة جديدة")}</button>
   {draft&&<form className={s.form} onSubmit={save}><h3>{draft.id?t("Modifier la zone","تعديل المنطقة"):t("Nouvelle zone","منطقة جديدة")}</h3><div className={s.fields}>
    <label className={s.field}><span>{t("Nom (FR)","الاسم بالفرنسية")}</span><input required value={draft.name_fr} maxLength={100} onChange={e=>setDraft({...draft,name_fr:e.target.value})}/></label>
    <label className={s.field}><span>{t("Nom (AR)","الاسم بالعربية")}</span><input required dir="rtl" value={draft.name_ar} maxLength={100} onChange={e=>setDraft({...draft,name_ar:e.target.value})}/></label>
    {(["min_pro_packs","min_home_packs"] as const).map(k=><label className={s.field} key={k}><span>{k==="min_pro_packs"?t("Minimum professionnel (packs)","الحد الأدنى للمهنيين (باك)"):t("Minimum particulier (packs)","الحد الأدنى للأفراد (باك)")}</span><input required type="number" min={1} max={10000} step={1} value={Number.isNaN(draft[k])?"":draft[k]} onChange={e=>setDraft({...draft,[k]:e.target.valueAsNumber})}/></label>)}</div>
    <label className={s.toggle}><input type="checkbox" checked={draft.active} onChange={e=>setDraft({...draft,active:e.target.checked})}/>{t("Zone desservie","منطقة مشمولة بالتوصيل")}</label><div className={s.actions}><button className={s.primary} type="submit" disabled={busy||loading}>{t("Enregistrer","حفظ")}</button><button className={s.outline} type="button" onClick={()=>setDraft(null)}>{t("Annuler","إلغاء")}</button></div></form>}
   {!loading&&!zones.length&&<p className={s.empty}>{t("Aucune zone configurée. Ajoutez les zones réellement desservies.","لا توجد مناطق. أضف المناطق التي توصل إليها فعلياً.")}</p>}
   <div className={s.offerList}>{zones.map(z=><article className={s.offer} key={z.id}><div><span className={s.badge} data-live={z.active}>{z.active?t("Livraison gratuite","توصيل مجاني"):t("Inactive","غير نشطة")}</span><h3>{t(z.name_fr,z.name_ar)}</h3><p>{t("Pro","مهني")}: {z.min_pro_packs} · {t("Particulier","فرد")}: {z.min_home_packs} {t("packs minimum","باك كحد أدنى")}</p></div><button className={s.outline} disabled={busy||loading} onClick={()=>setDraft({...z})}>{t("Modifier","تعديل")}</button></article>)}</div>
 </>:<>
 <p className={s.note}>{t("Les demandes reçues ne sont ni des ventes ni des réservations. Vérifiez le client et les prix avant confirmation (prochaine étape).","الطلبات الواردة ليست مبيعات ولا حجوزات. تحقق من الحريف والأسعار قبل التأكيد (المرحلة التالية).")}</p>
 <div className={s.stats}><div><small>{t("Dernières demandes","آخر الطلبات")}</small><strong>{orders.length}</strong></div><div><small>{t("Packs demandés","الباكات المطلوبة")}</small><strong>{orders.reduce((v,o)=>v+o.total_packs,0)}</strong></div></div>
 <div className={s.fields}><label className={s.field}><span>{t("Recherche","البحث")}</span><input value={query} onChange={e=>setQuery(e.target.value)} placeholder={t("Référence, nom, téléphone","مرجع، اسم، هاتف")}/></label><label className={s.field}><span>{t("Zone","المنطقة")}</span><select value={zoneFilter} onChange={e=>setZoneFilter(e.target.value)}><option value="">{t("Toutes","الكل")}</option>{[...new Map(orders.map(o=>[o.zone_fr,zoneName(o)])).entries()].map(([value,label])=><option key={value} value={value}>{label}</option>)}</select></label></div>
 <div className={s.actions}><button className={mode==="list"?s.primary:s.outline} onClick={()=>setMode("list")}>{t("Liste","قائمة")}</button><button className={mode==="kanban"?s.primary:s.outline} onClick={()=>setMode("kanban")}>Kanban</button></div>
 {!loading&&!filtered.length&&<p className={s.empty}>{t("Aucune demande à afficher.","لا توجد طلبات للعرض.")}</p>}
 <div className={mode==="kanban"?s.orderBoard:s.offerList}>{mode==="kanban"&&<h3>{t("En attente","في الانتظار")} · {filtered.length}</h3>}{filtered.map(o=><button className={s.orderCard} key={o.id} onClick={()=>setSelected(o)}><span className={s.badge}>{t("En attente","في الانتظار")}</span><strong>{o.reference}</strong><b>{o.customer_name}</b><small>{zoneName(o)} · {date(o)}</small><span>{o.total_packs} {t("packs","باك")} · {o.indicative_total_millimes===null?t("À chiffrer","في انتظار التسعير"):publicMoney(o.indicative_total_millimes)}</span></button>)}</div>
 {selected&&<div className={s.overlay}><section className={s.modal} role="dialog" aria-modal="true"><div className={s.bar}><h3>{selected.reference}</h3><button className={s.outline} onClick={()=>setSelected(null)}>{t("Fermer","إغلاق")}</button></div><strong>{selected.customer_name} · {selected.audience==="pro"?t("Professionnel","مهني"):t("Particulier","فرد")}</strong><a href={"tel:+216"+selected.phone} dir="ltr">{selected.phone}</a><p>{zoneName(selected)} · {selected.address}</p><p>{t("Date souhaitée","التاريخ المرغوب")}: {selected.requested_date??t("Au plus tôt","في أقرب وقت")}</p>{selected.notes&&<p>{selected.notes}</p>}
 <div className={s.orderLines}>{selected.website_order_items.map((l,i)=><div key={i}><b>{l.brand} · {l.name}</b><small>{formatVolume(l.size_ml)} · {l.bottles_per_pack} / pack</small><span>{l.quantity} {t("packs","باك")} × {l.price_millimes===null?t("Prix à confirmer","السعر للتأكيد"):publicMoney(l.price_millimes)}</span></div>)}</div><strong>{t("Livraison gratuite","التوصيل مجاني")}</strong><strong>{t("Total indicatif","المجموع التقديري")}: {selected.indicative_total_millimes===null?t("À confirmer","للتأكيد"):publicMoney(selected.indicative_total_millimes)}</strong><a className={s.primary} href={"https://wa.me/216"+selected.phone+"?text="+encodeURIComponent(t("Bonjour, concernant votre demande ","مرحبا، بخصوص طلبك ")+selected.reference)} target="_blank" rel="noopener noreferrer">WhatsApp ↗</a></section></div>}
 </>}
 {loading&&<p className={s.empty}>{t("Chargement…","جارٍ التحميل…")}</p>}
 </section>
}
