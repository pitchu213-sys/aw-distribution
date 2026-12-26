"use client";
import {useCallback,useEffect,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {formatVolume,parsePublicPrice,publicMoney,offerColumns,productColumns,safePhoto,settingsColumns,type SiteSettings,type WebsiteOffer,type WebsiteProduct} from "../site/website-data";
import {localDay,type Lang} from "./workspace-data";
import Icon from "./driver-icons";
import s from "./website.module.css";

type Source={id:string;brand:string;name:string;size_ml:number;bottles_per_pack:number;active:boolean};
type Publication=WebsiteProduct&{product_id:string;published:boolean};
type OfferDraft=Omit<WebsiteOffer,"id"> & {id?:string};
type Tab="webCatalogue"|"webOffers"|"webSettings";
const emptyOffer=():OfferDraft=>({title_fr:"",title_ar:"",body_fr:"",body_ar:"",starts_on:null,ends_on:null,published:false});
type ContentKey=Exclude<keyof SiteSettings,"id"|"catalogue_live"|"individuals_enabled"|"orders_enabled"|"customer_accounts_enabled">;
export default function Website({client,lang,tab}:{client:SupabaseClient;lang:Lang;tab:Tab}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const [settings,setSettings]=useState<SiteSettings|null>(null),[draft,setDraft]=useState<SiteSettings|null>(null);
 const [sources,setSources]=useState<Source[]>([]),[publications,setPublications]=useState<Publication[]>([]),[photos,setPhotos]=useState<Record<string,string>>({});
 const [offers,setOffers]=useState<WebsiteOffer[]>([]),[offer,setOffer]=useState<OfferDraft|null>(null);
 const [loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState(""),[ok,setOk]=useState(false),[search,setSearch]=useState("");
 const [priceEdit,setPriceEdit]=useState<{id:string;value:string;name:string}|null>(null);
 const [pending,setPending]=useState<{source:Source;action:"publish"|"withdraw"|"refresh"}|null>(null);
 const load=useCallback(async()=>{
  setLoading(true);setError("");
  try{
   const config=await client.from("website_settings").select(settingsColumns).eq("id",1).single();
   if(config.error||!config.data)throw Error("settings");
   setSettings(config.data as unknown as SiteSettings);setDraft(config.data as unknown as SiteSettings);
   if(tab==="webCatalogue"){
    const [src,pub,img]=await Promise.all([
     client.from("products").select("id,brand,name,size_ml,bottles_per_pack,active").order("brand").order("name").limit(1000),
     client.from("website_products").select(productColumns+",product_id,published").limit(1000),
     client.from("product_photos").select("product_id,image_data").limit(1000)]);
    if(src.error||pub.error||img.error)throw Error("catalogue");
    setSources(src.data as Source[]);setPublications(pub.data as unknown as Publication[]);
    setPhotos(Object.fromEntries((img.data??[]).map(x=>[x.product_id,x.image_data])));
   }
   if(tab==="webOffers"){
    const result=await client.from("website_offers").select(offerColumns).order("starts_on",{ascending:false,nullsFirst:false});
    if(result.error)throw Error("offers");setOffers(result.data as unknown as WebsiteOffer[]);
   }
  }catch{setError("load")}finally{setLoading(false)}
 },[client,tab]);
 useEffect(()=>{void load()},[load]);
 const write=async(work:()=>Promise<void>)=>{
  if(busy||loading)return;setBusy(true);setError("");setOk(false);
  try{await work();setOk(true);await load()}catch{setError("save")}finally{setBusy(false)}
 };
 const publication=(id:string)=>publications.find(p=>p.product_id===id);
 const confirmProduct=()=>{const item=pending;if(!item)return;setPending(null);void write(async()=>{
   const row=publication(item.source.id);
   if(item.action==="withdraw"){
    if(!row)throw Error("publication");
    const result=await client.from("website_products").update({published:false}).eq("id",row.id).select("id");if(result.error||result.data?.length!==1)throw Error("save");
   }else{
    // Re-read only public-safe metadata and the approved product photo.
    const [source,photo]=await Promise.all([client.from("products").select("id,brand,name,size_ml,bottles_per_pack,active").eq("id",item.source.id).single(),client.from("product_photos").select("image_data").eq("product_id",item.source.id).maybeSingle()]);
    if(source.error||!source.data?.active||photo.error)throw Error("source");
    const p=source.data as Source;
    // If the source changed after the confirmation was shown, stop; review again.
    if(p.brand!==item.source.brand||p.name!==item.source.name||p.size_ml!==item.source.size_ml||p.bottles_per_pack!==item.source.bottles_per_pack||safePhoto(photo.data?.image_data)!==safePhoto(photos[p.id]))throw Error("changed");
    const data={product_id:p.id,brand:p.brand,name:p.name,size_ml:p.size_ml,bottles_per_pack:p.bottles_per_pack,image_data:safePhoto(photo.data?.image_data),published:true};
    const result=await client.from("website_products").upsert(data,{onConflict:"product_id"}).select("id");if(result.error||result.data?.length!==1)throw Error("save");
   }
 })};
 const saveOffer=(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();if(!offer)return;
  if(offer.starts_on&&offer.ends_on&&offer.starts_on>offer.ends_on){setError("dates");return}
  if(offer.published&&!window.confirm(t("Confirmer la publication de cette offre aux visiteurs du site ?","هل تؤكد نشر هذا العرض للزوار؟")))return;
  const {id,...payload}=offer;
  void write(async()=>{const result=id?await client.from("website_offers").update(payload).eq("id",id).select("id"):await client.from("website_offers").insert(payload).select("id");if(result.error||result.data?.length!==1)throw Error("save");setOffer(null)})
 };
 const saveSettings=(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();if(!draft)return;
  if(!window.confirm(t("Publier ces paramètres sur le site public ?","هل تؤكد نشر هذه الإعدادات في الموقع العمومي؟")))return;
  const {id,orders_enabled:ignoredOrders,customer_accounts_enabled:ignoredAccounts,...payload}=draft;void write(async()=>{const result=await client.from("website_settings").update(payload).eq("id",id).select("id");if(result.error||result.data?.length!==1)throw Error("save")})
 };
 const today=localDay();
 const fields:[ContentKey,string,string,number][]=[["phone","Téléphone / WhatsApp (8 chiffres)","الهاتف / واتساب (8 أرقام)",8],["zones_fr","Zones de livraison (FR)","مناطق التوصيل بالفرنسية",250],["zones_ar","Zones de livraison (AR)","مناطق التوصيل بالعربية",250],["hero_line1_fr","Titre, ligne 1 (FR)","العنوان، السطر 1 (فرنسية)",60],["hero_line2_fr","Titre, ligne 2 (FR)","العنوان، السطر 2 (فرنسية)",80],["hero_desc_fr","Présentation (FR)","التقديم بالفرنسية",400],["hero_line1_ar","Titre, ligne 1 (AR)","العنوان، السطر 1 (عربية)",60],["hero_line2_ar","Titre, ligne 2 (AR)","العنوان، السطر 2 (عربية)",80],["hero_desc_ar","Présentation (AR)","التقديم بالعربية",400]];
 const disabled=busy||loading||error==="load";
 return <section className={s.wrap}>
  <header className={s.header}><div><span className={s.eyebrow}><Icon name="store" size={17}/> {t("Site web public","الموقع الإلكتروني العمومي")}</span><h2>{tab==="webCatalogue"?t("Catalogue en ligne","الكتالوج الإلكتروني"):tab==="webOffers"?t("Offres publiques","العروض العمومية"):t("Contenu & contact","المحتوى والاتصال")}</h2></div><a href="/site" target="_blank" rel="noopener noreferrer" className={s.outline}>{t("Voir le site ↗","عرض الموقع ↗")}</a></header>
  {error&&<p role="alert" className={s.error}>{error==="dates"?t("La date de fin précède la date de début.","تاريخ النهاية قبل تاريخ البداية."):error==="load"?t("Chargement impossible. Actualisez avant toute modification.","تعذر التحميل. حدّث الصفحة قبل التعديل."):t("Modification non confirmée. Actualisez puis réessayez.","لم يتأكد الحفظ. حدّث الصفحة ثم أعد المحاولة.")}</p>}
  {ok&&!error&&<p className={s.success} role="status">{t("Modification enregistrée.","تم حفظ التعديل.")}</p>}
  <div className={s.bar}><span className={s.badge} data-live={settings?.catalogue_live===true}>{settings?settings.catalogue_live?t("Catalogue réel activé","الكتالوج الحقيقي مفعّل"):t("Aperçu des marques","معاينة العلامات"):t("Vérification…","جارٍ التحقق…")}</span><button className={s.outline} type="button" onClick={()=>{setOk(false);setOffer(null);void load()}} disabled={busy||loading}><Icon name="refresh" size={16}/> {t("Actualiser","تحديث")}</button></div>
  {loading?<p className={s.empty}>{t("Chargement…","جارٍ التحميل…")}</p>:<>
   {tab==="webCatalogue"&&<><p className={s.note}>{t("Choisissez les produits à publier. Seuls la marque, le nom, le format, les bouteilles par pack et la photo sont copiés. Les tarifs internes et le stock restent privés. Après modification d’une fiche, actualisez sa publication ici.","اختر المنتجات المراد نشرها. يتم نسخ العلامة والتسمية والحجم والقوارير بالباك والصورة فقط. الأسعار الداخلية والمخزون خاصان. بعد تعديل بطاقة منتج حدّث نشرها هنا.")}</p>
    <div className={s.stats}><div><small>{t("Produits actifs","منتجات نشطة")}</small><strong>{sources.filter(p=>p.active).length}</strong></div><div><small>{t("Sélectionnés pour le site","مختارة للموقع")}</small><strong>{publications.filter(p=>p.published).length}</strong></div></div>
    <label className={s.field}><span>{t("Rechercher un produit","ابحث عن منتج")}</span><input value={search} onChange={e=>setSearch(e.target.value)} placeholder={t("Marque ou désignation","العلامة أو التسمية")}/></label>
    <div className={s.grid}>{sources.filter(p=>(p.brand+" "+p.name).toLowerCase().includes(search.toLowerCase())).map(p=>{const pub=publication(p.id);const photo=safePhoto(photos[p.id]);const changed=pub?.published&&(pub.brand!==p.brand||pub.name!==p.name||pub.size_ml!==p.size_ml||pub.bottles_per_pack!==p.bottles_per_pack||pub.image_data!==photo);return <article className={s.product} key={p.id}>
    <div className={s.photo}>{photo?<img src={photo} alt={p.name} loading="lazy"/>:<Icon name="package" size={42}/>}</div><div className={s.productBody}><span className={s.brand}>{p.brand}</span><h3>{p.name}</h3><p>{formatVolume(p.size_ml)} · {p.bottles_per_pack} {t("bouteilles / pack","قارورة / باك")}</p><span className={s.badge} data-live={pub?.published===true}>{!p.active?t("Archivé","مؤرشف"):pub?.published?changed?t("À actualiser","يتطلب تحديثاً"):settings?.catalogue_live?t("Publié","منشور"):t("Prêt à publier","جاهز للنشر"):t("Non publié","غير منشور")}</span>
    {pub?.published&&<div className={s.priceRow}><span>{pub.public_price_millimes!=null?publicMoney(pub.public_price_millimes)+t(" / pack"," / باك"):t("Prix masqué","السعر مخفي")}</span><button type="button" className={s.outline} disabled={disabled} onClick={()=>setPriceEdit({id:pub.id,value:pub.public_price_millimes==null?"":(pub.public_price_millimes/1000).toFixed(3),name:p.name})}>{t("Prix public","السعر العمومي")}</button></div>}
    {pub?.published?<div className={s.actions}><button type="button" className={s.outline} disabled={disabled||!p.active} onClick={()=>setPending({source:p,action:"refresh"})}>{t("Actualiser la fiche","تحديث البطاقة")}</button><button type="button" className={s.danger} disabled={disabled} onClick={()=>setPending({source:p,action:"withdraw"})}>{t("Retirer","سحب النشر")}</button></div>:<button className={s.primary} type="button" disabled={disabled||!p.active} onClick={()=>setPending({source:p,action:"publish"})}>{t("Publier","نشر")}</button>}</div></article>})}</div>
    {!sources.length&&<p className={s.empty}>{t("Ajoutez d’abord des produits dans Stock → Produits & tarifs.","أضف منتجات أولاً في المخزون ← المنتجات والأسعار.")}</p>}
   </>}
   {tab==="webOffers"&&<><p className={s.note}>{t("Les promotions publiques sont indépendantes des trois tarifs de vente internes. Une offre publiée n'est visible que pendant les dates choisies.","العروض العمومية مستقلة عن أسعار البيع الداخلية الثلاثة. العرض المنشور يظهر خلال التواريخ المحددة فقط.")}</p>
    <button className={s.primary} type="button" disabled={disabled} onClick={()=>{setOffer(emptyOffer());setError("");setOk(false)}}>{t("+ Nouvelle offre","+ عرض جديد")}</button>
    {offer&&<form className={s.form} onSubmit={saveOffer}><h3>{offer.id?t("Modifier l’offre","تعديل العرض"):t("Nouvelle offre","عرض جديد")}</h3><div className={s.fields}>
    {([["title_fr","Titre (FR)","العنوان بالفرنسية",120],["title_ar","Titre (AR)","العنوان بالعربية",120],["body_fr","Description (FR)","الوصف بالفرنسية",500],["body_ar","Description (AR)","الوصف بالعربية",500]] as const).map(([key,fr,ar,max])=><label className={s.field} key={key}><span>{t(fr,ar)}</span>{key.startsWith("body")?<textarea required rows={3} maxLength={max} value={offer[key]} onChange={e=>setOffer(o=>o?{...o,[key]:e.target.value}:o)} disabled={disabled}/>:<input required maxLength={max} value={offer[key]} onChange={e=>setOffer(o=>o?{...o,[key]:e.target.value}:o)} disabled={disabled}/>}</label>)}
    {(["starts_on","ends_on"] as const).map(key=><label className={s.field} key={key}><span>{key==="starts_on"?t("Début (facultatif)","البداية (اختياري)"):t("Fin (facultatif)","النهاية (اختياري)")}</span><input type="date" value={offer[key]??""} onChange={e=>setOffer(o=>o?{...o,[key]:e.target.value||null}:o)} disabled={disabled}/></label>)}</div>
    <label className={s.toggle}><input type="checkbox" checked={offer.published} onChange={e=>setOffer(o=>o?{...o,published:e.target.checked}:o)} disabled={disabled}/>{t("Publier aux dates définies (sinon brouillon)","النشر خلال التواريخ المحددة (وإلا مسودة)")}</label>
    <div className={s.actions}><button className={s.primary} disabled={disabled} type="submit">{t("Enregistrer","حفظ")}</button><button className={s.outline} type="button" onClick={()=>setOffer(null)} disabled={busy}>{t("Annuler","إلغاء")}</button></div></form>}
    {offers.length===0&&<p className={s.empty}>{t("Aucune offre créée.","لا توجد عروض بعد.")}</p>}
    <div className={s.offerList}>{offers.map(o=>{const status=!o.published?t("Brouillon","مسودة"):o.starts_on&&o.starts_on>today?t("Programmée","مبرمجة"):o.ends_on&&o.ends_on<today?t("Expirée","منتهية"):t("En ligne","منشورة");return <article className={s.offer} key={o.id}><div><span className={s.badge} data-live={status===t("En ligne","منشورة")}>{status}</span><h3>{lang==="fr"?o.title_fr:o.title_ar}</h3><p>{lang==="fr"?o.body_fr:o.body_ar}</p><small>{o.starts_on??"—"} → {o.ends_on??"—"}</small></div><div className={s.actions}><button className={s.outline} type="button" disabled={disabled} onClick={()=>setOffer({...o})}>{t("Modifier","تعديل")}</button>{o.published&&<button type="button" className={s.danger} disabled={disabled} onClick={()=>{if(window.confirm(t("Retirer cette offre du site ?","سحب هذا العرض من الموقع؟")))void write(async()=>{const r=await client.from("website_offers").update({published:false}).eq("id",o.id).select("id");if(r.error||r.data?.length!==1)throw Error("save");setOffer(null)})}}>{t("Retirer","سحب النشر")}</button>}</div></article>})}</div>
   </>}
   {tab==="webSettings"&&draft&&<form className={s.form} onSubmit={saveSettings}>
    <h3>{t("Activation du catalogue","تفعيل الكتالوج")}</h3>
    <label className={s.toggle}><input type="checkbox" checked={draft.catalogue_live} onChange={e=>setDraft({...draft,catalogue_live:e.target.checked})} disabled={disabled}/><span><b>{t("Catalogue réel","الكتالوج الحقيقي")}</b><small>{t("Remplace les marques d’aperçu par les produits publiés. Publiez les produits avant d’activer.","يستبدل العلامات التجريبية بالمنتجات المنشورة. انشر المنتجات قبل التفعيل.")}</small></span></label>
    <label className={s.toggle}><input type="checkbox" checked={draft.individuals_enabled} onChange={e=>setDraft({...draft,individuals_enabled:e.target.checked})} disabled={disabled}/><span><b>{t("Demandes des particuliers","طلبات الأفراد")}</b><small>{t("Affiche le service et le profil particulier sur le site.","يعرض خدمة الأفراد واختيار نوع الحريف.")}</small></span></label>
    <h3>{t("Textes et coordonnées","النصوص ومعلومات الاتصال")}</h3><div className={s.fields}>{fields.map(([key,fr,ar,max])=><label className={s.field} key={key}><span>{t(fr,ar)}</span>{key.includes("desc")?<textarea required maxLength={max} rows={4} dir={key.endsWith("_ar")?"rtl":"ltr"} value={draft[key]} onChange={e=>setDraft({...draft,[key]:e.target.value})} disabled={disabled}/>:<input required maxLength={max} dir={key.endsWith("_ar")?"rtl":"ltr"} pattern={key==="phone"?"[0-9]{8}":undefined} inputMode={key==="phone"?"tel":undefined} value={draft[key]} onChange={e=>setDraft({...draft,[key]:e.target.value})} disabled={disabled}/>}</label>)}</div>
    <button className={s.primary} type="submit" disabled={disabled}>{t("Enregistrer et publier","حفظ ونشر")}</button>
   </form>}
  </>}
  {priceEdit&&<div className={s.overlay}><form role="dialog" aria-modal="true" className={s.modal} onSubmit={e=>{e.preventDefault();const value=parsePublicPrice(priceEdit.value);if(value===undefined){setError("price");return}if(!window.confirm(t("Confirmer le prix public ?","هل تؤكد السعر العمومي؟")))return;const id=priceEdit.id;setPriceEdit(null);void write(async()=>{const r=await client.from("website_products").update({public_price_millimes:value}).eq("id",id).select("id");if(r.error||r.data?.length!==1)throw Error("save")})}}><h3>{t("Prix public du pack","السعر العمومي للباك")}</h3><strong>{priceEdit.name}</strong><p>{t("Indépendant des tarifs de vente internes. Laissez vide pour masquer le prix.","مستقل عن الأسعار الداخلية. اتركه فارغاً لإخفاء السعر.")}</p><label className={s.field}><span>{t("Prix en DT (facultatif)","السعر بالدينار (اختياري)")}</span><input inputMode="decimal" maxLength={10} value={priceEdit.value} onChange={e=>setPriceEdit({...priceEdit,value:e.target.value})}/></label>{error==="price"&&<p className={s.error}>{t("Prix invalide.","السعر غير صالح.")}</p>}<div className={s.actions}><button className={s.primary} type="submit">{t("Enregistrer","حفظ")}</button><button type="button" className={s.outline} onClick={()=>{setPriceEdit(null);setError("")}}>{t("Annuler","إلغاء")}</button></div></form></div>}
    {pending&&<div className={s.overlay} role="presentation"><section role="dialog" aria-modal="true" aria-labelledby="confirm-website" className={s.modal}><h3 id="confirm-website">{pending.action==="withdraw"?t("Retirer du site ?","سحب المنتج من الموقع؟"):t("Confirmer la fiche publique","تأكيد بطاقة المنتج العمومية")}</h3>{pending.action!=="withdraw"&&safePhoto(photos[pending.source.id])&&<img src={safePhoto(photos[pending.source.id])!} alt={pending.source.name}/>}<strong>{pending.source.brand} · {pending.source.name}</strong><p>{formatVolume(pending.source.size_ml)} · {pending.source.bottles_per_pack} {t("bouteilles / pack","قارورة / باك")}</p><p>{t("Cette action ne modifie ni le stock ni les tarifs.","هذه العملية لا تغير المخزون ولا الأسعار.")}</p><div className={s.actions}><button className={s.primary} type="button" onClick={confirmProduct}>{t("Confirmer","تأكيد")}</button><button className={s.outline} type="button" onClick={()=>setPending(null)}>{t("Annuler","إلغاء")}</button></div></section></div>}
 </section>
}
