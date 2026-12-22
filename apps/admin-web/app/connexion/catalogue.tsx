"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {formatMoney} from "@aw/shared";
import styles from "./catalogue.module.css";
import {PhotoEditor} from "./product-photo";

type Kind="products"|"suppliers";
type Lang="fr"|"ar";
type Category="water"|"soft_drink"|"other";
type Common={id:string;code:string;name:string;active:boolean;version:number};
type Product=Common&{brand:string;category:Category;size_ml:number;bottles_per_pack:number;packs_per_pallet:number|null;sale_price_per_pack_millimes:number|null;offer1_pack_millimes:number|null;offer2_pack_millimes:number|null;sale_price_bottle_millimes:number|null;sale_price_pack_millimes:number|null};
type Supplier=Common&{phone:string|null;address:string|null};
type Draft={code:string;name:string;brand:string;category:Category;size:string;pack:string;pallet:string;price:string;offer1:string;offer2:string;phone:string;address:string;active:boolean};
const blank=(kind:Kind):Draft=>({code:(kind==="products"?"P-":"F-")+crypto.randomUUID().slice(0,8).toUpperCase(),name:"",brand:"",category:"water",size:"",pack:"",pallet:"",price:"",offer1:"",offer2:"",phone:"",address:"",active:true});
const columns={products:"id,code,name,brand,category,size_ml,bottles_per_pack,packs_per_pallet,sale_price_per_pack_millimes,offer1_pack_millimes,offer2_pack_millimes,sale_price_bottle_millimes,sale_price_pack_millimes,active,version",suppliers:"id,code,name,phone,address,active,version"};
function integer(value:string,min:number,max:number):number|null{
  if(!/^\d+$/.test(value.trim()))return null;
  const n=Number(value);return Number.isSafeInteger(n)&&n>=min&&n<=max?n:null;
}
export function packPrice(value:string):number|null{
  const v=value.trim().replace(",",".");
  if(!/^\d{1,12}(?:\.\d{1,3})?$/.test(v))return null;
  const [whole,fraction=""]=v.split(".");
  const p=BigInt(whole)*1000n+BigInt(fraction.padEnd(3,"0"));
  return p>=1n&&p<=999999999999999n?Number(p):null;
}
function priceText(n:number|null):string{
  if(n===null)return "";
  return Math.floor(n/1000)+","+String(n%1000).padStart(3,"0");
}
export default function Catalogue({client,kind,lang}:{client:SupabaseClient;kind:Kind;lang:Lang}){
  const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
  const isProduct=kind==="products";
  const [rows,setRows]=useState<(Product|Supplier)[]>([]);
  const [loading,setLoading]=useState(true);
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState<"load"|"invalid"|"duplicate"|"conflict"|"save"|null>(null);
  const [message,setMessage]=useState(false);
  const [search,setSearch]=useState("");
  const [draft,setDraft]=useState<Draft|null>(null);
  const [editing,setEditing]=useState<Common|null>(null);
  const generation=useRef(0);
  const mounted=useRef(true);
  const load=async()=>{
    const gen=++generation.current;
    setLoading(true);
    try{
      const result=await client.from(kind).select(columns[kind]).order("code").limit(1000);
      if(gen!==generation.current||!mounted.current)return;
      if(result.error){setError("load");setRows([]);return}
      setRows(result.data as unknown as (Product|Supplier)[]);
    }catch{if(gen===generation.current&&mounted.current){setError("load");setRows([])}}
    finally{if(gen===generation.current&&mounted.current)setLoading(false)}
  };
  useEffect(()=>{mounted.current=true;void load();return()=>{mounted.current=false;generation.current++}},[client,kind]); // component is keyed by kind
  const start=()=>{
    setEditing(null);setDraft(blank(kind));setError(null);setMessage(false);
  };
  const edit=(r:Product|Supplier)=>{
    const initial={...blank(kind),code:r.code,name:r.name,active:r.active};
    if(isProduct){const p=r as Product;Object.assign(initial,{brand:p.brand,category:p.category,size:String(p.size_ml),pack:String(p.bottles_per_pack),pallet:p.packs_per_pallet===null?"":String(p.packs_per_pallet),price:priceText(p.sale_price_per_pack_millimes),offer1:priceText(p.offer1_pack_millimes),offer2:priceText(p.offer2_pack_millimes)})}
    else{const s=r as Supplier;Object.assign(initial,{phone:s.phone??"",address:s.address??""})}
    setEditing(r);setDraft(initial);setError(null);setMessage(false);
  };
  const change=<K extends keyof Draft>(key:K,value:Draft[K])=>setDraft(d=>d?{...d,[key]:value}:null);
  const save=async(e:FormEvent<HTMLFormElement>)=>{
    e.preventDefault();if(!draft||busy)return;
    setMessage(false);setError(null);
    const code=draft.code.trim().toUpperCase(),name=draft.name.trim();
    if(!/^[A-Z0-9][A-Z0-9._-]{1,39}$/.test(code)||!name||name.length>120){setError("invalid");return}
    let payload:Record<string,unknown>={code,name,active:draft.active};
    if(isProduct){
      const offer1=draft.offer1.trim()?packPrice(draft.offer1):null,offer2=draft.offer2.trim()?packPrice(draft.offer2):null;
      const size=integer(draft.size,1,1000000),pack=integer(draft.pack,1,1000),pallet=draft.pallet.trim()?integer(draft.pallet,1,10000):null,price=draft.price.trim()?packPrice(draft.price):null;
      if(!draft.brand.trim()||draft.brand.trim().length>80||size===null||pack===null||(draft.pallet.trim()&&pallet===null)||(draft.offer1.trim()&&!offer1)||(draft.offer2.trim()&&!offer2)||((offer1!==null||offer2!==null)&&price===null)||(draft.price.trim()&&price===null)){setError("invalid");return}
      payload={...payload,brand:draft.brand.trim(),category:draft.category,size_ml:size,bottles_per_pack:pack,packs_per_pallet:pallet,sale_price_per_pack_millimes:price,offer1_pack_millimes:offer1,offer2_pack_millimes:offer2};
    }else{
      if(draft.phone.trim().length>40||draft.address.trim().length>300){setError("invalid");return}
      payload={...payload,phone:draft.phone.trim()||null,address:draft.address.trim()||null};
    }
    setBusy(true);
    try{
      const result=editing?
        await client.from(kind).update(payload).eq("id",editing.id).eq("version",editing.version).select("id"):
        await client.from(kind).insert(payload).select("id");
      if(!mounted.current)return;
      if(result.error){setError(result.error.code==="23505"?"duplicate":"save");return}
      if(result.data?.length!==1){setError("conflict");return}
      setDraft(null);setEditing(null);setMessage(true);
      await load();
    }catch{if(mounted.current)setError("save")}
    finally{if(mounted.current)setBusy(false)}
  };
  const errorMessage=error==="load"?t("Impossible de charger les données. Réessayez.","تعذر تحميل البيانات. أعد المحاولة."):
    error==="invalid"?t("Vérifiez les champs. Le prix accepte jusqu’à 3 décimales et doit être positif.","تحقق من الحقول. السعر موجب وبحد أقصى ثلاث منازل عشرية."):
    error==="duplicate"?t("Cette référence existe déjà.","هذا المرجع موجود بالفعل."):
    error==="conflict"?t("Enregistrement non modifié. Actualisez la liste puis réessayez.","لم يتم الحفظ. حدّث القائمة ثم أعد المحاولة."):
    t("Enregistrement non confirmé. Actualisez la liste avant de réessayer.","لم يتأكد الحفظ. حدّث القائمة قبل إعادة المحاولة.");
  const prior=editing&&isProduct?editing as Product:null;
  const suggestion=prior?.sale_price_bottle_millimes!=null?prior.sale_price_bottle_millimes*prior.bottles_per_pack:null;
  const legacy=editing&&isProduct?(editing as Product).sale_price_pack_millimes:null;
  const q=search.trim().toLowerCase();
  const filtered=rows.filter(r=>(r.code+" "+r.name+(isProduct?" "+(r as Product).brand:"")).toLowerCase().includes(q));
  const field=(key:"code"|"name"|"brand"|"size"|"pack"|"pallet"|"price"|"offer1"|"offer2"|"phone"|"address",label:string,opts:{required?:boolean;maxLength?:number;inputMode?:"numeric"|"decimal"|"tel";placeholder?:string}={})=><label className={styles.field} key={key}><span>{label}{opts.required?" *":""}</span><input value={draft?.[key]??""} onChange={e=>change(key,e.target.value)} disabled={busy} required={opts.required} maxLength={opts.maxLength} inputMode={opts.inputMode} placeholder={opts.placeholder}/></label>;
  return <section className={styles.catalogue}>
    <div className={styles.head}><div><h2>{isProduct?t("Produits","المنتجات"):t("Fournisseurs","الموردون")}</h2><p>{isProduct?t("Catalogue et prix de vente indicatif","دليل المنتجات وسعر البيع المبدئي"):t("Référentiel de fournisseurs","دليل الموردين")}</p></div><button type="button" className={styles.primary} disabled={busy} onClick={start}>{isProduct?t("+ Produit","+ منتج"):t("+ Fournisseur","+ مورد")}</button></div>
    <p className={styles.notice}>{t("Base de développement : utilisez des données d’essai uniquement. Aucune quantité de stock ou dette n’est créée.","قاعدة التطوير: استعمل بيانات اختبار فقط. لا يتم إنشاء كميات مخزون أو ديون.")}</p>
    {error&&<div role="alert" className={styles.error}>{errorMessage}</div>}
    {message&&<div role="status" className={styles.success}>{t("Enregistrement confirmé.","تم الحفظ بنجاح.")}</div>}
    {draft&&<form className={styles.form} onSubmit={save}>
      <h3>{editing?t("Modifier","تعديل"):t("Nouvelle fiche","إضافة سجل")}</h3>
      {isProduct&&editing&&<PhotoEditor key={editing.id} client={client} id={editing.id} lang={lang}/>}
      <div className={styles.fields}>
        {field("code",t("Référence","المرجع"),{required:true,maxLength:40})}
        {field("name",t("Désignation","التسمية"),{required:true,maxLength:120})}
        {isProduct?<>{field("brand",t("Marque","العلامة"),{required:true,maxLength:80})}
          <label className={styles.field}><span>{t("Catégorie","الصنف")}</span><select value={draft.category} disabled={busy} onChange={e=>change("category",e.target.value as Category)}><option value="water">{t("Eau","مياه")}</option><option value="soft_drink">{t("Boisson gazeuse","مشروب غازي")}</option><option value="other">{t("Autre","أخرى")}</option></select></label>
          {field("size",t("Contenance (ml)","السعة (مل)"),{required:true,inputMode:"numeric",maxLength:7,placeholder:"1500"})}
          {field("pack",t("Bouteilles / pack","قوارير / حزمة"),{required:true,inputMode:"numeric",maxLength:4,placeholder:"6"})}
          {field("pallet",t("Packs / palette (facultatif)","حزم / منصة (اختياري)"),{inputMode:"numeric",maxLength:5})}
          {field("price",t("Prix normal / pack (DT)","السعر العادي للحزمة (د.ت)"),{inputMode:"decimal",maxLength:16,placeholder:"4,200"})}
          {field("offer1",t("Offre 1 / pack (DT)","العرض الأول / حزمة"),{inputMode:"decimal",maxLength:16,placeholder:"4,000"})}
          {field("offer2",t("Offre 2 / pack (DT)","العرض الثاني / حزمة"),{inputMode:"decimal",maxLength:16,placeholder:"3,800"})}
        </>:<>{field("phone",t("Téléphone (facultatif)","الهاتف (اختياري)"),{inputMode:"tel",maxLength:40})}{field("address",t("Adresse (facultatif)","العنوان (اختياري)"),{maxLength:300})}</>}
      </div>
      {isProduct&&legacy!==null&&<p className={styles.notice}>{t("Ancienne valeur saisie (unité à confirmer) : ","القيمة السابقة (الوحدة بحاجة إلى تأكيد): ")}{formatMoney(legacy)}. {t("Ancienne saisie conservée ; vérifiez le prix actuel du pack.","تم حفظ القيمة السابقة؛ تحقق من سعر الحزمة الحالي.")}</p>}
      {isProduct&&suggestion!==null&&prior?.sale_price_per_pack_millimes===null&&<p className={styles.packPreview}>{t("Suggestion à vérifier (ancien prix bouteille × format initial) : ","اقتراح للتحقق (سعر القارورة السابق × التعبئة الأصلية): ")}<strong>{formatMoney(suggestion)}</strong> <button type="button" className={styles.secondary} disabled={busy} onClick={()=>change("price",priceText(suggestion))}>{t("Utiliser","استعمال")}</button></p>}
      <label className={styles.active}><input type="checkbox" checked={draft.active} onChange={e=>change("active",e.target.checked)} disabled={busy}/>{t("Actif (décocher pour archiver)","نشط (ألغِ الاختيار للأرشفة)")}</label>
      <div className={styles.actions}><button className={styles.primary} type="submit" disabled={busy}>{busy?t("Enregistrement…","جارٍ الحفظ…"):t("Enregistrer","حفظ")}</button><button type="button" className={styles.secondary} disabled={busy} onClick={()=>{setDraft(null);setEditing(null);setError(null)}}>{t("Annuler","إلغاء")}</button></div>
    </form>}
    <div className={styles.searchRow}><input aria-label={t("Rechercher","بحث")} placeholder={t("Rechercher par nom ou référence…","ابحث بالاسم أو المرجع…")} value={search} onChange={e=>setSearch(e.target.value)}/><button className={styles.secondary} disabled={busy||loading} onClick={()=>{setError(null);setMessage(false);setDraft(null);setEditing(null);void load()}}>{t("Actualiser","تحديث")}</button></div>
    {loading?<p className={styles.empty}>{t("Chargement…","جارٍ التحميل…")}</p>:filtered.length===0?<p className={styles.empty}>{t("Aucun résultat.","لا توجد سجلات.")}</p>:<div className={styles.list}>{filtered.map(r=><article className={styles.item} key={r.id}><div className={styles.itemMain}><span className={styles.code}>{r.code}</span><strong>{r.name}</strong>{isProduct?<><small>{(r as Product).brand} · {(r as Product).size_ml} ml · {(r as Product).bottles_per_pack} / pack</small><span className={styles.price}>{(r as Product).sale_price_per_pack_millimes===null?t("Prix pack à confirmer","سعر الحزمة بحاجة للتأكيد"):formatMoney((r as Product).sale_price_per_pack_millimes!)+t(" / pack"," / حزمة")}</span><small>Offre 1 : {(r as Product).offer1_pack_millimes==null?"—":formatMoney((r as Product).offer1_pack_millimes!)} · Offre 2 : {(r as Product).offer2_pack_millimes==null?"—":formatMoney((r as Product).offer2_pack_millimes!)}</small></>:<small>{(r as Supplier).phone??t("Pas de téléphone","لا يوجد هاتف")}</small>}</div><div className={styles.itemActions}><span className={r.active?styles.badge:styles.inactive}>{r.active?t("Actif","نشط"):t("Archivé","مؤرشف")}</span><button className={styles.secondary} disabled={busy} onClick={()=>edit(r)}>{t("Modifier","تعديل")}</button></div></article>)}</div>}
    {rows.length===1000&&<p>{t("Liste limitée aux 1 000 premières références.","القائمة محدودة بأول 1000 مرجع.")}</p>}
  </section>
}
