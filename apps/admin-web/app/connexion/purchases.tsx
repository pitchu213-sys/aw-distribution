"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {formatMoney} from "@aw/shared";
import s from "./catalogue.module.css";
import p from "./purchases.module.css";
import {type SupplierInvoice,type PaymentInput,DocumentPicker,PaymentForm,RetrySupplier,parseAmount,amountText,showSupplierPhoto,supplierCommand} from "./supplier-common";
import {receiptPdf,savePdf} from "./supplier-pdf";
import f from "./finance.module.css";

type Lang="fr"|"ar";
type Product={id:string;code:string;name:string;brand:string;size_ml:number;bottles_per_pack:number;active:boolean};
type Supplier={id:string;name:string;code:string;active:boolean};
type Invoice={id:string;supplier_id:string;supplier_name:string;invoice_reference:string;invoice_date:string;received_on:string;status:"draft"|"confirmed"|"cancelled";amount_millimes:number;version:number};
type Line={id:string;position:number;product_id:string;product_name:string;product_brand:string;product_code:string;size_ml:number;bottles_per_pack:number;packs:number;cost_basis:"bottle"|"pack";unit_cost_millimes:number;amount_millimes:number};
type Lot={id:string;lot_number:number;received_on:string;purchase_line_id:string;purchase_lines:Line&{purchase_invoices:{invoice_reference:string;supplier_name:string}}};
type DraftLine={key:string;product_id:string;bottles_per_pack:number;packs:string;cost_basis:"bottle"|"pack";price:string;scannedLabel?:string;scannedRef?:string};
type Draft={id:string;version:number|null;supplier_id:string;reference:string;invoice_date:string;received_on:string;lines:DraftLine[];discount:string;vat:string;stamp:string;due:string;photo:string|null;ocrNet:number|null;scannedSupplier?:string};
const headerCols="id,supplier_id,supplier_name,invoice_reference,invoice_date,received_on,status,amount_millimes,version";
const lineCols="id,position,product_id,product_name,product_brand,product_code,size_ml,bottles_per_pack,packs,cost_basis,unit_cost_millimes,amount_millimes";
const today=()=>new Intl.DateTimeFormat("sv-SE",{timeZone:"Africa/Tunis",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
const newLine=():DraftLine=>({key:crypto.randomUUID(),product_id:"",bottles_per_pack:0,packs:"",cost_basis:"pack",price:""});
const newDraft=():Draft=>({id:crypto.randomUUID(),version:null,supplier_id:"",reference:"",invoice_date:today(),received_on:today(),lines:[newLine()],discount:"0",vat:"0",stamp:"0",due:"",photo:null,ocrNet:null});
function priceToMillimes(v:string):number|null{
  const m=v.trim().replace(",",".");
  if(!/^\d{1,5}(?:\.\d{1,3})?$/.test(m))return null;
  const [w,f=""]=m.split(".");
  const val=Number(BigInt(w)*1000n+BigInt(f.padEnd(3,"0")));
  return val>0&&val<=99999999?val:null;
}
const priceText=(v:number)=>Math.floor(v/1000)+","+String(v%1000).padStart(3,"0");
const packQty=(x:string)=>/^\d+$/.test(x.trim())&&Number(x)>0&&Number(x)<=100000?Number(x):null;
function lineAmount(l:DraftLine):number|null{
  const packs=packQty(l.packs),cost=priceToMillimes(l.price);
  if(!packs||!cost||l.bottles_per_pack<=0)return null;
  const total=packs*cost*(l.cost_basis==="bottle"?l.bottles_per_pack:1);
  return Number.isSafeInteger(total)?total:null;
}
const lotLabel=(n:number)=>"LOT-"+String(n).padStart(6,"0");

function AddReference({client,lang,product,disabled,onAdded,label="",code=""}:{client:SupabaseClient;lang:Lang;product:boolean;disabled:boolean;onAdded:(r:Product|Supplier)=>void;label?:string;code?:string}){
 const t=(a:string,b:string)=>lang==="fr"?a:b;
 const [name,setName]=useState(label),[ref,setRef]=useState(code.toUpperCase()),[brand,setBrand]=useState(""),[size,setSize]=useState(""),[pack,setPack]=useState(""),[category,setCategory]=useState("water"),[busy,setBusy]=useState(false),[err,setErr]=useState("");
 const lock=useRef(false);
 const valid=name.trim().length>0&&name.trim().length<=120&&/^[A-Z0-9][A-Z0-9._-]{1,39}$/.test(ref.trim())&&(!product||brand.trim().length>0&&brand.trim().length<=80&&/^\d+$/.test(size)&&Number(size)>=1&&Number(size)<=1000000&&/^\d+$/.test(pack)&&Number(pack)>=1&&Number(pack)<=1000);
 async function add(){if(!valid||lock.current||disabled)return;lock.current=true;setBusy(true);setErr("");try{
 const row={code:ref.trim(),name:name.trim(),...(product?{brand:brand.trim(),size_ml:Number(size),bottles_per_pack:Number(pack),category}:{})};
 const r=await client.from(product?"products":"suppliers").insert(row).select(product?"id,code,name,brand,size_ml,bottles_per_pack,active":"id,code,name,active").single();
 if(r.error)throw Error(r.error.message);onAdded(r.data as unknown as Product|Supplier);
 }catch(e){setErr(e instanceof Error?e.message:"Erreur")}finally{lock.current=false;setBusy(false)}}
 return <details className={p.line}><summary>{product?t("+ Nouveau produit","+ منتج جديد"):t("+ Nouveau fournisseur","+ مورد جديد")}</summary><div className={s.fields}><label className={s.field}>{t("Code unique","رمز فريد")}<input value={ref} onChange={e=>setRef(e.target.value.toUpperCase())} maxLength={40} disabled={disabled||busy}/></label><label className={s.field}>{t("Nom","الاسم")}<input value={name} onChange={e=>setName(e.target.value)} maxLength={120} disabled={disabled||busy}/></label>{product&&<><label className={s.field}>{t("Marque","العلامة")}<input value={brand} onChange={e=>setBrand(e.target.value)} maxLength={80} disabled={disabled||busy}/></label><label className={s.field}>{t("Contenance (ml)","الحجم (مل)")}<input value={size} onChange={e=>setSize(e.target.value)} inputMode="numeric" disabled={disabled||busy}/></label><label className={s.field}>{t("Bouteilles / pack","قوارير بالحزمة")}<input value={pack} onChange={e=>setPack(e.target.value)} inputMode="numeric" disabled={disabled||busy}/></label><label className={s.field}>{t("Catégorie","الصنف")}<select value={category} onChange={e=>setCategory(e.target.value)} disabled={disabled||busy}><option value="water">{t("Eau","ماء")}</option><option value="soft_drink">{t("Boisson gazeuse","مشروب غازي")}</option><option value="other">{t("Autre","آخر")}</option></select></label></>}</div>{err&&<small className={s.error}>{err}</small>}<button type="button" className={s.secondary} disabled={disabled||busy||!valid} onClick={()=>void add()}>{t("Créer et sélectionner","إنشاء واختيار")}</button>{product&&<small>{t("Les prix de vente et la photo se configurent ensuite dans Produits.","تضبط أسعار البيع والصورة لاحقاً في المنتجات.")}</small>}</details>
}
export default function Purchases({client,lang,initialTab="invoices",initialNew=false,initialInvoice,embedded=false}:{client:SupabaseClient;lang:Lang;initialTab?:"invoices"|"lots";initialNew?:boolean;initialInvoice?:string;embedded?:boolean}){
  const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
  const [tab,setTab]=useState<"invoices"|"lots">(initialTab);
  const [products,setProducts]=useState<Product[]>([]),[suppliers,setSuppliers]=useState<Supplier[]>([]),[invoices,setInvoices]=useState<Invoice[]>([]),[lots,setLots]=useState<Lot[]>([]);
  const [draft,setDraft]=useState<Draft|null>(()=>initialNew?newDraft():null),[detail,setDetail]=useState<{invoice:Invoice;lines:Line[];financial:SupplierInvoice}|null>(null);
  const [search,setSearch]=useState(""),[busy,setBusy]=useState(false),[loading,setLoading]=useState(true),[error,setError]=useState<string|null>(null),[notice,setNotice]=useState<string|null>(null);
  const [cash,setCash]=useState(0),[scanMsg,setScanMsg]=useState(""),[photo,setPhoto]=useState<string|null>(null);
  const [approval,setApproval]=useState<"confirm"|"cancel"|null>(null);
  const mounted=useRef(true),request=useRef(0),operation=useRef(false),initialOpened=useRef(false);
  async function load(){
    const seq=++request.current;setLoading(true);
    try{
      const [a,b,c,d]=await Promise.all([
        client.from("products").select("id,code,name,brand,size_ml,bottles_per_pack,active").order("code").limit(1000),
        client.from("suppliers").select("id,code,name,active").order("name").limit(1000),
        client.from("purchase_invoices").select(headerCols).order("invoice_date",{ascending:false}).order("id").limit(200),
        client.from("purchase_lots").select("id,lot_number,received_on,purchase_line_id,purchase_lines("+lineCols+",purchase_invoices(invoice_reference,supplier_name))").order("received_on",{ascending:false}).order("lot_number",{ascending:false}).limit(300),
      ]);
      if(!mounted.current||seq!==request.current)return;
      if(a.error||b.error||c.error||d.error){setError("load");return}
      setProducts(a.data as Product[]);setSuppliers(b.data as Supplier[]);setInvoices(c.data as Invoice[]);setLots(d.data as unknown as Lot[]);
    }catch{if(mounted.current&&seq===request.current)setError("load")}
    finally{if(mounted.current&&seq===request.current)setLoading(false)}
  }
  useEffect(()=>{mounted.current=true;void load();return()=>{mounted.current=false;request.current++}},[client]);
  useEffect(()=>{if(initialInvoice&&!initialOpened.current&&invoices.length){const invoice=invoices.find(i=>i.id===initialInvoice);if(invoice){initialOpened.current=true;void open(invoice)}}},[initialInvoice,invoices]);
  const allowedProducts=products.filter(x=>x.active),allowedSuppliers=suppliers.filter(x=>x.active);
  function begin(){setScanMsg("");setDraft(newDraft());setDetail(null);setApproval(null);setError(null);setNotice(null)}
  function change<K extends keyof Draft>(key:K,value:Draft[K]){setDraft(d=>d?{...d,[key]:value}:null)}
  function changeLine(key:string,patch:Partial<DraftLine>){setDraft(d=>d?{...d,lines:d.lines.map(l=>l.key===key?{...l,...patch}:l)}:null)}
  async function open(inv:Invoice,edit=false){
    if(operation.current)return;operation.current=true;setBusy(true);setError(null);setNotice(null);setApproval(null);
    try{
      const [h,l,financial,overview]=await Promise.all([client.from("purchase_invoices").select(headerCols).eq("id",inv.id).single(),client.from("purchase_lines").select(lineCols).eq("invoice_id",inv.id).order("position"),client.rpc("aw_supplier_detail",{p_invoice:inv.id}),client.rpc("aw_supplier_overview")]);
      if(!mounted.current)return;
      if(h.error||l.error||financial.error||overview.error||!h.data||!l.data||!financial.data){setError("load");return}
      const invoice=h.data as Invoice,lines=l.data as Line[],fin=financial.data as SupplierInvoice;setCash(overview.data.cash_millimes);setScanMsg("");
      if(edit&&invoice.status==="draft"){
        setDraft({id:invoice.id,version:invoice.version,supplier_id:invoice.supplier_id,reference:invoice.invoice_reference,invoice_date:invoice.invoice_date,received_on:invoice.received_on,discount:amountText(fin.discount_millimes),vat:amountText(fin.vat_millimes),stamp:amountText(fin.stamp_millimes),due:fin.due_date??"",photo:null,ocrNet:null,
          lines:lines.map(l=>({key:l.id,product_id:l.product_id,bottles_per_pack:l.bottles_per_pack,packs:String(l.packs),cost_basis:l.cost_basis,price:priceText(l.unit_cost_millimes)}))});setDetail(null);
      }else{setDraft(null);setDetail({invoice,lines,financial:fin})}
    }catch{if(mounted.current)setError("load")}
    finally{operation.current=false;if(mounted.current)setBusy(false)}
  }
  const validLine=(l:DraftLine)=>allowedProducts.some(x=>x.id===l.product_id&&x.bottles_per_pack===l.bottles_per_pack)&&lineAmount(l)!==null;
  const total=draft?.lines.reduce((sum,l)=>sum+(lineAmount(l)??0),0)??0;
  const disc=parseAmount(draft?.discount??""),vat=parseAmount(draft?.vat??""),stamp=parseAmount(draft?.stamp??"");
  const net=disc===null||vat===null||stamp===null?null:total-disc+vat+stamp;
  const valid=!!draft&&net!==null&&net>0&&Number.isSafeInteger(net)&&disc!==null&&disc<=total&&allowedSuppliers.some(x=>x.id===draft.supplier_id)&&draft.reference.trim().length>0&&draft.reference.trim().length<=120&&!!draft.invoice_date&&!!draft.received_on&&draft.invoice_date<=today()&&draft.received_on<=today()&&draft.lines.length>0&&draft.lines.every(validLine)&&Number.isSafeInteger(total);
  const getError=(code:string|undefined)=>code==="23505"?"duplicate":code==="40001"?"conflict":code==="22023"||code==="23514"?"invalid":"save";
  async function save(e:FormEvent<HTMLFormElement>){
    e.preventDefault();if(!draft||!valid||operation.current)return;
    if(draft.ocrNet!==null&&draft.ocrNet!==net&&!window.confirm(t("Le montant calculé diffère de la lecture. Confirmez après vérification de la facture originale.","المجموع مختلف عن القراءة. هل تحققت من الفاتورة الأصلية؟")))return;
    operation.current=true;setBusy(true);setError(null);setNotice(null);
    try{
      const result=await client.rpc("aw_supplier_save_draft",{p_id:draft.id,p_expected_version:draft.version,p_supplier_id:draft.supplier_id,p_reference:draft.reference.trim(),p_invoice_date:draft.invoice_date,p_received_on:draft.received_on,
        p_terms:{discount_millimes:disc,vat_millimes:vat,stamp_millimes:stamp,due_date:draft.due||null,photo:draft.photo},p_lines:draft.lines.map(l=>({product_id:l.product_id,bottles_per_pack:l.bottles_per_pack,packs:packQty(l.packs),cost_basis:l.cost_basis,unit_cost_millimes:priceToMillimes(l.price)}))});
      if(!mounted.current)return;
      if(result.error||result.data!==draft.id){setError(getError(result.error?.code));return}
      setDraft(null);setNotice("saved");await load();
    }catch{if(mounted.current)setError("save")}
    finally{operation.current=false;if(mounted.current)setBusy(false)}
  }
  async function transition(){
    if(!detail||approval!=="cancel"||operation.current)return;
    const action=approval,inv=detail.invoice;operation.current=true;setBusy(true);setError(null);
    try{
      const result=await client.rpc("aw_transition_purchase",{p_id:inv.id,p_expected_version:inv.version,p_action:action});
      if(!mounted.current)return;
      if(result.error||result.data!==inv.id){setError(getError(result.error?.code));return}
      setDetail(null);setApproval(null);setNotice("cancelled");await load();
    }catch{if(mounted.current)setError("save")}
    finally{operation.current=false;if(mounted.current)setBusy(false)}
  }
  async function confirmPurchase(payment:PaymentInput){
    if(!detail||operation.current)throw Error("Opération en cours");
    const inv=detail.invoice;operation.current=true;setBusy(true);setError(null);
    try{
      await supplierCommand(client,"confirm",{invoice_id:inv.id,version:inv.version,payment});
      const r=await client.rpc("aw_supplier_detail",{p_invoice:inv.id});
      if(r.error||!r.data){setDetail(null);setApproval(null);setNotice("confirmed");await load();return}
      if(mounted.current){setDetail({...detail,invoice:{...inv,status:"confirmed",version:r.data.version},financial:r.data});setApproval(null);setNotice("confirmed");await load()}
    }finally{operation.current=false;if(mounted.current)setBusy(false)}
  }
  function printReceipt(prices:boolean,print:boolean){if(!detail)return;try{savePdf(receiptPdf(detail.financial,prices),"AW-BR-"+detail.invoice.id.slice(0,8),print)}catch(e){setScanMsg(e instanceof Error?e.message:"PDF")}}
  async function scan(){
    if(!draft?.photo||operation.current)return;
    if(!window.confirm(t("Envoyer cette photo au service IA configuré par votre entreprise ? Les données lues devront être vérifiées.","إرسال هذه الصورة لخدمة الذكاء الاصطناعي الخاصة بالشركة؟ يجب مراجعة البيانات بعد القراءة.")))return;
    operation.current=true;setBusy(true);setScanMsg("");
    try{
      const session=await client.auth.getSession();const token=session.data.session?.access_token;if(!token)throw Error("Session expirée");
      const r=await fetch("/api/scan-invoice",{method:"POST",headers:{Authorization:"Bearer "+token,"Content-Type":"application/json"},body:JSON.stringify({image:draft.photo})});
      const v=await r.json();if(!r.ok)throw Error(v.error??"Erreur de lecture");
      const norm=(x:string)=>x.normalize("NFD").replace(/[\u0300-\u036f]/g,"").toUpperCase().replace(/[^A-Z0-9]/g,"");
      const matchSupplier=allowedSuppliers.filter(x=>norm(x.name)===norm(v.supplier_name)&&norm(v.supplier_name));
      const lines:DraftLine[]=v.lines.map((l:{reference:string;label:string;packs:number|null;unit_cost_millimes:number|null})=>{
        const matches=allowedProducts.filter(x=>(!!l.reference&&norm(x.code)===norm(l.reference))|| (!!l.label&&(norm(x.name)===norm(l.label)||norm(x.brand+" "+x.name)===norm(l.label))));
        const found=matches.length===1?matches[0]:null;
        return {...newLine(),product_id:found?.id??"",bottles_per_pack:found?.bottles_per_pack??0,packs:l.packs!=null?String(l.packs):"",price:l.unit_cost_millimes!=null?amountText(l.unit_cost_millimes):"",scannedLabel:l.label,scannedRef:l.reference};
      });
      setDraft(d=>d?{...d,supplier_id:matchSupplier.length===1?matchSupplier[0].id:"",reference:v.reference,invoice_date:v.invoice_date??"",lines,discount:v.discount_millimes==null?"":amountText(v.discount_millimes),vat:v.vat_millimes==null?"":amountText(v.vat_millimes),stamp:v.stamp_millimes==null?"":amountText(v.stamp_millimes),ocrNet:v.net_millimes??null,scannedSupplier:v.supplier_name}:null);
      setScanMsg(t("Lecture terminée. Vérifiez chaque champ, complétez les produits non reconnus et les montants manquants.","تمت القراءة. تحقق من كل خانة وأكمل المنتجات والمبالغ غير المقروءة."));
    }catch(e){setScanMsg(e instanceof Error?e.message:"Erreur de lecture")}finally{operation.current=false;setBusy(false)}
  }
  const status=(v:Invoice["status"])=>v==="confirmed"?t("Validée","مؤكدة"):v==="cancelled"?t("Annulée","ملغاة"):t("Brouillon","مسودة");
  const basis=(value:"bottle"|"pack")=>value==="bottle"?t("bouteille","قارورة"):t("pack","حزمة");
  const err=error==="duplicate"?t("Cette référence existe déjà pour ce fournisseur.","رقم الفاتورة موجود لهذا المورد."):error==="conflict"?t("Le document a changé ou a été enregistré. Actualisez avant de réessayer.","تغيّرت الوثيقة أو تم حفظها. حدّث القائمة قبل إعادة المحاولة."):error==="invalid"?t("Vérifiez le fournisseur, le conditionnement, les dates et les coûts. Une fiche a peut-être changé.","تحقق من المورد والتعبئة والتواريخ والأسعار؛ قد تكون بيانات المنتج تغيّرت."):error==="load"?t("Chargement impossible. Actualisez la liste.","تعذر تحميل البيانات. حدّث القائمة."):t("Enregistrement non confirmé. Actualisez pour vérifier le résultat avant de réessayer.","لم يتأكد الحفظ. حدّث القائمة للتحقق من النتيجة قبل إعادة المحاولة.");
  const q=search.trim().toLowerCase();
  const shown=invoices.filter(i=>(i.invoice_reference+" "+i.supplier_name).toLowerCase().includes(q));
  const visibleLots=lots.filter(l=>l.purchase_lines&&(lotLabel(l.lot_number)+" "+l.purchase_lines.product_name+" "+l.purchase_lines.product_brand+" "+l.purchase_lines.purchase_invoices?.invoice_reference).toLowerCase().includes(q));
  const switchTab=(next:"invoices"|"lots")=>{setTab(next);setSearch("");setDraft(null);setDetail(null);setApproval(null);setError(null);setNotice(null)};
  return <section className={s.catalogue}>
    <div className={s.head}><div><h2>{tab==="lots"?t("Lots d’achat","دفعات الشراء"):initialNew?t("Nouvelle réception","استلام جديد"):t("Factures fournisseurs","فواتير الموردين")}</h2><p>{t("Factures fournisseurs et coût d’origine","فواتير الموردين وتكلفة الشراء الأصلية")}</p></div>{tab==="invoices"&&<button className={s.primary} disabled={busy||loading} onClick={begin}>{t("+ Achat","+ شراء")}</button>}</div>
    {!embedded&&<div className={p.tabs}><button aria-pressed={tab==="invoices"} disabled={busy} onClick={()=>switchTab("invoices")}>{t("Factures","الفواتير")}</button><button aria-pressed={tab==="lots"} disabled={busy} onClick={()=>switchTab("lots")}>{t("Lots d’achat","دفعات الشراء")}</button></div>}
    <p className={s.notice}>{t("La validation enregistre la réception, les lots, le stock et le règlement de la facture.","التأكيد يسجل الاستلام والدفعات والمخزون وخلاص الفاتورة.")}</p>
    {error&&<div role="alert" className={s.error}>{err}</div>}
    {notice&&<div role="status" className={s.success}>{notice==="saved"?t("Brouillon enregistré.","تم حفظ المسودة."):notice==="confirmed"?t("Achat validé et stock du dépôt crédité.","تم تأكيد الشراء وإضافة الكمية للمستودع."):t("Brouillon annulé.","تم إلغاء المسودة.")}</div>}
    {!loading&&(!allowedProducts.length||!allowedSuppliers.length)&&tab==="invoices"&&<p className={s.notice}>{t("Vous pouvez créer les références manquantes directement dans le brouillon.","يمكن إنشاء المراجع الناقصة مباشرة في المسودة.")}</p>}
    {draft&&tab==="invoices"&&<form className={s.form} onSubmit={save}>
      <h3>{draft.version?t("Modifier le brouillon","تعديل المسودة"):t("Nouvelle facture fournisseur","فاتورة مورد جديدة")}</h3>
      <div className={p.line}><DocumentPicker label={t("Photo de la facture fournisseur (facultatif)","صورة فاتورة المورد (اختيارية)")} lang={lang} value={draft.photo} onChange={v=>change("photo",v)}/><button type="button" className={s.secondary} disabled={busy||!draft.photo} onClick={()=>void scan()}>{busy?t("Traitement…","جارٍ المعالجة…"):t("Analyser la facture (IA)","قراءة الفاتورة بالذكاء الاصطناعي")}</button><small>{t("La saisie manuelle reste disponible. L’analyse remplace les champs lus; vérifiez-les avant validation.","الإدخال اليدوي متاح. القراءة تعوض الخانات المقروءة؛ تحقق منها قبل التأكيد.")}</small>{scanMsg&&<p className={s.notice}>{scanMsg}</p>}</div>
      {draft.scannedSupplier&&<p className={s.notice}>{t("Fournisseur lu : ","المورد المقروء: ")}{draft.scannedSupplier}</p>}
      <div className={s.fields}>
        <label className={s.field}>{t("Fournisseur","المورد")}<select value={draft.supplier_id} onChange={e=>change("supplier_id",e.target.value)} required disabled={busy}><option value="">{t("Choisir…","اختر…")}</option>{allowedSuppliers.map(x=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
        <label className={s.field}>{t("N° facture fournisseur","رقم فاتورة المورد")}<input value={draft.reference} onChange={e=>change("reference",e.target.value)} maxLength={120} required disabled={busy}/></label>
        <label className={s.field}>{t("Date de facture","تاريخ الفاتورة")}<input type="date" value={draft.invoice_date} max={today()} onChange={e=>change("invoice_date",e.target.value)} required disabled={busy}/></label>
        <label className={s.field}>{t("Date de réception","تاريخ الاستلام")}<input type="date" value={draft.received_on} max={today()} onChange={e=>change("received_on",e.target.value)} required disabled={busy}/></label>
      </div>
      {!draft.supplier_id&&<AddReference key={draft.scannedSupplier??"supplier"} client={client} lang={lang} product={false} disabled={busy} label={draft.scannedSupplier} onAdded={r=>{setSuppliers(a=>[...a,r as Supplier]);change("supplier_id",r.id)}}/>}
      <div className={p.lineHead}><h3>{t("Articles reçus","المنتجات المستلمة")}</h3><button type="button" className={s.secondary} disabled={busy||draft.lines.length>=100} onClick={()=>change("lines",[...draft.lines,newLine()])}>{t("+ Article","+ منتج")}</button></div>
      {draft.lines.map((l,index)=><div className={p.line} key={l.key}>
        <div className={p.lineHead}><strong>{t("Article","منتج")} {index+1}</strong><button type="button" className={s.secondary} disabled={busy||draft.lines.length===1} onClick={()=>change("lines",draft.lines.filter(x=>x.key!==l.key))}>{t("Retirer","إزالة")}</button></div>
        {l.scannedLabel&&<small className={s.notice}>{t("Ligne lue : ","السطر المقروء: ")}{l.scannedRef} · {l.scannedLabel}</small>}
        <label className={s.field}>{t("Produit","المنتج")}<select value={l.product_id} required disabled={busy} onChange={e=>changeLine(l.key,{product_id:e.target.value,bottles_per_pack:allowedProducts.find(x=>x.id===e.target.value)?.bottles_per_pack??0})}><option value="">{t("Choisir…","اختر…")}</option>{allowedProducts.map(x=><option key={x.id} value={x.id}>{x.brand} · {x.name} · {x.size_ml} ml ({x.bottles_per_pack}/pack)</option>)}</select></label>
        {!l.product_id&&<AddReference key={l.key+(l.scannedLabel??"")} client={client} lang={lang} product disabled={busy} label={l.scannedLabel} code={l.scannedRef} onAdded={r=>{const prod=r as Product;setProducts(a=>[...a,prod]);changeLine(l.key,{product_id:prod.id,bottles_per_pack:prod.bottles_per_pack})}}/>}
        {l.product_id&&!allowedProducts.some(x=>x.id===l.product_id&&x.bottles_per_pack===l.bottles_per_pack)&&<div className={s.notice}>{t("Conditionnement modifié : vérifiez la quantité et confirmez le nouveau conditionnement.","تغيّرت التعبئة: تحقق من الكمية وأكد التعبئة الجديدة.")} <button type="button" className={s.secondary} disabled={busy||!allowedProducts.some(x=>x.id===l.product_id)} onClick={()=>changeLine(l.key,{bottles_per_pack:allowedProducts.find(x=>x.id===l.product_id)?.bottles_per_pack??0})}>{t("Actualiser","تحديث")}</button></div>}
        <div className={s.fields}>
          <label className={s.field}>{t("Quantité (packs)","الكمية (حزم)")}<input value={l.packs} onChange={e=>changeLine(l.key,{packs:e.target.value})} placeholder="100" inputMode="numeric" required disabled={busy}/></label>
          <label className={s.field}>{t("Prix d’achat par","سعر الشراء لكل")}<select value={l.cost_basis} disabled={busy} onChange={e=>changeLine(l.key,{cost_basis:e.target.value as DraftLine["cost_basis"],price:""})}><option value="pack">{t("Pack","حزمة")}</option><option value="bottle">{t("Bouteille","قارورة")}</option></select></label>
          <label className={s.field}>{t("Prix d’achat (DT)","ثمن الشراء (د.ت)")}<input value={l.price} onChange={e=>changeLine(l.key,{price:e.target.value})} placeholder={l.cost_basis==="pack"?"3,200":"0,500"} inputMode="decimal" required disabled={busy} maxLength={10}/></label>
          <div className={p.amount}><small>{t("Montant de ligne","مبلغ السطر")}</small><strong>{lineAmount(l)===null?"—":formatMoney(lineAmount(l)!)}</strong></div>
        </div>
        {l.bottles_per_pack>0&&<small className={p.muted}>{l.bottles_per_pack} {t("bouteilles / pack","قوارير / حزمة")} · {(packQty(l.packs)??0)*l.bottles_per_pack} {t("bouteilles","قارورة")}</small>}
      </div>)}
      <div className={s.fields}>{([["discount",t("Remise (DT)","خصم")],["vat","TVA (DT)"],["stamp",t("Timbre (DT)","طابع")]] as const).map(([k,label])=><label className={s.field} key={k}>{label}<input inputMode="decimal" value={draft[k]} onChange={e=>change(k,e.target.value)} disabled={busy} required/></label>)}<label className={s.field}>{t("Échéance facultative","أجل الدفع اختياري")}<input type="date" value={draft.due} onChange={e=>change("due",e.target.value)} disabled={busy}/></label></div>
      <p className={s.notice}>{t("Remise, TVA et timbre sont saisis séparément; le coût d’origine des lots reste le prix unitaire saisi.","الخصم والأداء والطابع منفصلة؛ تبقى تكلفة الدفعة هي سعر الشراء الأصلي المدخل.")}</p>
      {draft.ocrNet!==null&&<p className={s.notice}>{t("Net lu : ","المجموع المقروء: ")}{formatMoney(draft.ocrNet)}{draft.ocrNet!==net&&t(" · Écart à vérifier"," · فارق يجب مراجعته")}</p>}
      <div className={p.total}><span>{t("Total marchandises","إجمالي البضاعة")}</span><strong>{formatMoney(total)}</strong></div><div className={p.total}><span>{t("Net à payer","الصافي للدفع")}</span><strong>{valid&&net!==null?formatMoney(net):"—"}</strong></div>
      <div className={s.actions}><button className={s.primary} type="submit" disabled={busy||!valid}>{t("Enregistrer le brouillon","حفظ المسودة")}</button><button className={s.secondary} type="button" disabled={busy} onClick={()=>setDraft(null)}>{t("Fermer","إغلاق")}</button></div>
    </form>}
    {detail&&tab==="invoices"&&<section className={s.form}>
      <div className={p.lineHead}><h3>{detail.invoice.invoice_reference}</h3><span className={detail.invoice.status==="confirmed"?s.badge:s.inactive}>{status(detail.invoice.status)}</span></div>
      <p>{detail.invoice.supplier_name} · {detail.invoice.invoice_date}</p><p>{t("Réception : ","الاستلام: ")}{detail.invoice.received_on}</p>
      {detail.lines.map(l=><div className={p.detailLine} key={l.id}><strong>{l.product_brand} · {l.product_name}</strong><small>{l.packs} packs · {l.packs*l.bottles_per_pack} {t("bouteilles","قارورة")}</small><small>{formatMoney(l.unit_cost_millimes)} / {basis(l.cost_basis)}</small><strong>{formatMoney(l.amount_millimes)}</strong></div>)}
      <div className={p.total}><span>{t("Total saisi","المجموع المدخل")}</span><strong>{formatMoney(detail.invoice.amount_millimes)}</strong></div>
      <div className={p.total}><span>{t("Remise / TVA / Timbre","خصم / أداء / طابع")}</span><strong>{[detail.financial.discount_millimes,detail.financial.vat_millimes,detail.financial.stamp_millimes].map(x=>formatMoney(x)).join(" / ")}</strong></div>
      <div className={p.total}><span>{t("Net à payer","الصافي للدفع")}</span><strong>{formatMoney(detail.financial.total_millimes)}</strong></div>
      {detail.financial.has_photo&&<button className={s.secondary} onClick={async()=>{try{setPhoto(await showSupplierPhoto(client,detail.invoice.id))}catch(e){setScanMsg(e instanceof Error?e.message:"Photo")}}}>{t("Facture originale","الفاتورة الأصلية")}</button>}
      {detail.invoice.status==="confirmed"&&<div className={p.line}><h3>Bon de réception</h3><p>{t("Marchandises reçues au dépôt central.","البضاعة مستلمة بالمستودع الرئيسي.")}</p>{[true,false].map(prices=><div className={s.actions} key={String(prices)}><button className={s.secondary} onClick={()=>printReceipt(prices,false)}>{prices?t("PDF avec prix","PDF بالأسعار"):t("PDF sans prix","PDF دون أسعار")}</button><button className={s.secondary} onClick={()=>printReceipt(prices,true)}>{prices?t("Imprimer avec prix","طباعة بالأسعار"):t("Imprimer sans prix","طباعة دون أسعار")}</button></div>)}</div>}
      {scanMsg&&<p className={s.notice}>{scanMsg}</p>}
      {approval==="confirm"?<PaymentForm client={client} lang={lang} maximum={detail.financial.total_millimes} cash={cash} allowZero onSubmit={confirmPurchase} onCancel={()=>setApproval(null)}/>:approval==="cancel"?<div className={p.confirm}><strong>{t("Annuler ce brouillon ?","إلغاء هذه المسودة؟")}</strong><small>{t("Le document reste dans l’historique.","ستبقى الوثيقة في السجل.")}</small><div className={s.actions}><button className={s.primary} disabled={busy} onClick={transition}>{t("Confirmer","تأكيد")}</button><button className={s.secondary} disabled={busy} onClick={()=>setApproval(null)}>{t("Retour","رجوع")}</button></div></div>:<div className={p.detailActions}>{detail.invoice.status==="draft"&&<><button className={s.primary} disabled={busy} onClick={()=>setApproval("confirm")}>{t("Valider l’achat","تأكيد الشراء")}</button><button className={s.secondary} disabled={busy} onClick={()=>void open(detail.invoice,true)}>{t("Modifier","تعديل")}</button><button className={s.secondary} disabled={busy} onClick={()=>setApproval("cancel")}>{t("Annuler le brouillon","إلغاء المسودة")}</button></>}<button className={s.secondary} disabled={busy} onClick={()=>setDetail(null)}>{t("Fermer","إغلاق")}</button></div>}
    </section>}
    <RetrySupplier client={client} lang={lang} onChanged={()=>{setDraft(null);setDetail(null);setApproval(null);void load()}}/>
    {photo&&<div className={f.overlay}><div className={f.sheet}><button className={f.secondary} onClick={()=>setPhoto(null)}>{t("Fermer","إغلاق")}</button><img className={f.fullPhoto} src={photo} alt={t("Facture originale","الفاتورة الأصلية")}/></div></div>}
    <div className={s.searchRow}><input aria-label={t("Rechercher","بحث")} value={search} onChange={e=>setSearch(e.target.value)} placeholder={t("Rechercher…","ابحث…")}/><button className={s.secondary} disabled={busy||loading} onClick={()=>{setError(null);setNotice(null);setDraft(null);setDetail(null);setApproval(null);void load()}}>{t("Actualiser","تحديث")}</button></div>
    {loading?<p className={s.empty}>{t("Chargement…","جارٍ التحميل…")}</p>:tab==="invoices"?shown.length===0?<p className={s.empty}>{t("Aucune facture.","لا توجد فواتير.")}</p>:<div className={s.list}>{shown.map(i=><article key={i.id} className={s.item}><div className={s.itemMain}><span className={s.code}>{i.invoice_date} · {i.invoice_reference}</span><strong>{i.supplier_name}</strong><span className={s.price}>{formatMoney(i.amount_millimes)}</span></div><div className={s.itemActions}><span className={i.status==="confirmed"?s.badge:s.inactive}>{status(i.status)}</span><button className={s.secondary} disabled={busy} onClick={()=>void open(i)}>{t("Ouvrir","فتح")}</button></div></article>)}</div>:visibleLots.length===0?<p className={s.empty}>{t("Aucun lot validé.","لا توجد دفعات مؤكدة.")}</p>:<div className={s.list}>{visibleLots.map(l=><article key={l.id} className={p.lot}><div className={p.lineHead}><span className={s.code}>{lotLabel(l.lot_number)}</span><span className={s.badge}>{l.received_on}</span></div><strong>{l.purchase_lines.product_brand} · {l.purchase_lines.product_name}</strong><small>{l.purchase_lines.purchase_invoices?.supplier_name} · {l.purchase_lines.purchase_invoices?.invoice_reference}</small><small>{t("Quantité initiale","الكمية الأصلية")}: {l.purchase_lines.packs} packs · {l.purchase_lines.packs*l.purchase_lines.bottles_per_pack} {t("bouteilles","قارورة")}</small><div className={p.total}><div><small>{t("Coût d’origine","التكلفة الأصلية")}</small><strong>{formatMoney(l.purchase_lines.unit_cost_millimes)} / {basis(l.purchase_lines.cost_basis)}</strong></div><strong>{formatMoney(l.purchase_lines.amount_millimes)}</strong></div></article>)}</div>}
    {(tab==="invoices"&&invoices.length===200||tab==="lots"&&lots.length===300||products.length===1000||suppliers.length===1000)&&<p className={s.notice}>{t("Résultats limités : 200 factures, 300 lots, 1 000 références. Recherche sur les éléments chargés.","عرض محدود: 200 فاتورة و300 دفعة و1000 مرجع؛ البحث في البيانات المحمّلة.")}</p>}
  </section>
}
