"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import s from "./catalogue.module.css";
import p from "./purchases.module.css";
import st from "./stock.module.css";
import dc from "./driver.module.css";
import {ProductPhoto,useProductPhotos} from "./product-photo";

type Lang="fr"|"ar";
type Loc={id:string;name:string;code:string;kind:"depot"|"truck"|"transit"};
type Prod={id:string;code:string;name:string;brand:string;bottles_per_pack:number;active:boolean};
type Balance={location_id:string;product_id:string;packs:number;revision:number};
type Kind="load"|"return"|"transfer"|"damage";
type Doc={id:string;kind:Kind|"receipt"|"inventory"|"sale"|"sale_return"|"sale_void";status:"pending"|"applied"|"rejected";source_id:string|null;destination_id:string|null;created_at:string;note:string;allocations:{lot_number:number;product_id:string;packs:number}[]};
type Count={id:string;location_id:string;product_id:string;expected_packs:number;counted_packs:number;status:"submitted"|"approved"|"rejected"|"surplus";note:string;created_at:string};
type Snapshot={admin:boolean;own:string|null;depot:string;locations:Loc[];products:Prod[];balances:Balance[];documents:Doc[];counts:Count[]};
type Move={id:string;kind:Kind;source:string;destination:string;note:string;lines:{key:string;product:string;packs:string}[]};
type CountForm={id:string;location:string;product:string;actual:string;note:string};
type Pending={type:"move"|"count";id:string;params:Record<string,unknown>};
const positive=(v:string)=>/^\d{1,9}$/.test(v)&&Number(v)>0?Number(v):null;
const nonnegative=(v:string)=>/^\d{1,12}$/.test(v)&&Number.isSafeInteger(Number(v))?Number(v):null;
const dateText=(v:string)=>new Date(v).toLocaleString("fr-TN",{timeZone:"Africa/Tunis",dateStyle:"short",timeStyle:"short"});
const lotLabel=(n:number)=>"LOT-"+String(n).padStart(6,"0");
export default function Stock({client,lang,userId,driverMode=false,initialAction,initialTab="stock",truckScope}:{client:SupabaseClient;lang:Lang;userId:string;driverMode?:boolean;initialAction?:"load";initialTab?:"stock"|"journal"|"counts";truckScope?:string}){
  const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
  const [data,setData]=useState<Snapshot|null>(null),[loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[error,setError]=useState<string|null>(null),[message,setMessage]=useState<string|null>(null);
  const [tab,setTab]=useState<"stock"|"journal"|"counts">(initialTab),[loc,setLoc]=useState(""),[search,setSearch]=useState("");
  const [move,setMove]=useState<Move|null>(null),[count,setCount]=useState<CountForm|null>(null),[pending,setPending]=useState<Pending|null>(null);
  const [review,setReview]=useState<{kind:"transfer"|"count";id:string;accept:boolean}|null>(null),[savedMove,setSavedMove]=useState<string|null>(null);
  const photos=useProductPhotos(client);const initialOpened=useRef(false);const [moveApproval,setMoveApproval]=useState<Pending|null>(null);
  const ready=useRef(true),generation=useRef(0),inFlight=useRef(false);
  const storage="aw-stock-pending-"+userId;
  const remember=(v:Pending|null)=>{setPending(v);try{if(v)sessionStorage.setItem(storage,JSON.stringify(v));else sessionStorage.removeItem(storage)}catch{}};
  async function load(){
    const seq=++generation.current;setLoading(true);
    try{
      const r=await client.rpc("aw_stock_overview");
      if(!ready.current||seq!==generation.current)return;
      if(r.error||!r.data){setData(null);setError("load");return}
      const raw=r.data as Snapshot;
      if(truckScope&&(!raw.admin||!raw.locations.some(x=>x.id===truckScope&&x.kind==="truck"))){setData(null);setError("denied");return}
      const d=truckScope?{...raw,admin:false,own:truckScope,balances:raw.balances.filter(x=>x.location_id===truckScope||x.location_id===raw.depot),documents:raw.documents.filter(x=>x.source_id===truckScope||x.destination_id===truckScope),counts:raw.counts.filter(x=>x.location_id===truckScope)}:raw;
      setData(d);setLoc(old=>d.locations.some(x=>x.id===old&&(d.admin||x.id===d.own||x.id===d.depot))?old:d.own||d.depot);
      let req:Pending|null=null;
      try{const raw=sessionStorage.getItem(storage);if(raw)req=JSON.parse(raw) as Pending}catch{}
      if(req&&((req.type==="move"&&d.documents.some(x=>x.id===req!.id))||(req.type==="count"&&d.counts.some(x=>x.id===req!.id)))){
        remember(null);setMove(null);setCount(null);setMessage("saved");if(req.type==="move"){setSavedMove(req.id);setTab("journal")}else setTab("counts");
      }else if(req){setPending(req)}
    }catch{if(ready.current&&seq===generation.current){setData(null);setError("load")}}
    finally{if(ready.current&&seq===generation.current)setLoading(false)}
  }
  useEffect(()=>{ready.current=true;void load();return()=>{ready.current=false;generation.current++}},[client,userId,truckScope]);
  const locations=data?.locations??[],products=data?.products??[],balances=data?.balances??[];
  const depot=data?.depot??"",own=data?.own??"",admin=!!data?.admin;
  const trucks=locations.filter(x=>x.kind==="truck"),displayLocs=locations.filter(x=>admin||x.id===own||x.id===depot);
  const owned=locations.filter(x=>x.kind!=="transit"&&(admin||x.id===own));
  const locationName=(id:string|null)=>locations.find(x=>x.id===id)?.name??(id?"—":t("Extérieur","خارج المخزون"));
  const productName=(id:string)=>{const x=products.find(p=>p.id===id);return x?x.brand+" · "+x.name:id.slice(0,8)};
  const balance=(location:string,product:string)=>balances.find(b=>b.location_id===location&&b.product_id===product)??{packs:0,revision:0};
  const kindLabel=(k:Doc["kind"])=>({load:t("Chargement","تحميل"),return:t("Retour dépôt","إرجاع للمستودع"),transfer:t("Transfert camion","تحويل بين الشاحنات"),damage:t("Casse","كسر"),receipt:t("Réception achat","استلام شراء"),inventory:t("Écart inventaire","تسوية الجرد"),sale:t("Vente","بيع"),sale_return:t("Retour client","مرتجع حريف"),sale_void:t("Annulation vente","إلغاء بيع")}[k]);
  const labelStatus=(x:Doc["status"])=>x==="pending"?t("En transit","قيد النقل"):x==="rejected"?t("Rejeté · retourné","مرفوض · أعيد"):t("Confirmé","مؤكد");
  const countStatus=(x:Count["status"])=>({submitted:t("À valider","بانتظار التأكيد"),approved:t("Validé","مؤكد"),rejected:t("Rejeté","مرفوض"),surplus:t("Surplus à justifier","زيادة بحاجة لتبرير")}[x]);
  const errorText=error==="load"?t("Stock indisponible. Actualisez.","تعذّر جلب المخزون. حدّث الصفحة."):error==="invalid"?t("Stock insuffisant ou saisie invalide. Vérifiez les quantités et actualisez.","المخزون غير كافٍ أو الإدخال غير صالح. تحقق من الكميات وحدّث."):error==="conflict"?t("Stock ou demande modifiés. Actualisez et recomptez si nécessaire.","تغيّرت البيانات. حدّث وأعد الجرد إن لزم."):error==="denied"?t("Action non autorisée.","العملية غير مسموحة."):t("Résultat non confirmé. Réessayez exactement la même demande ou actualisez pour retrouver son statut.","النتيجة غير مؤكدة. أعد نفس الطلب أو حدّث لمعرفة حالته.");
  function start(k:Kind){
    const first=admin?(trucks[0]?.id??""):own;
    setMove({id:crypto.randomUUID(),kind:k,source:k==="load"?depot:k==="damage"&&admin?depot:first,destination:k==="load"?first:k==="return"?depot:k==="transfer"?(trucks.find(x=>x.id!==first)?.id??""):"",note:"",lines:[{key:crypto.randomUUID(),product:"",packs:""}]});
    setCount(null);setError(null);setMessage(null);setSavedMove(null);setTab("stock");
  }
  useEffect(()=>{if(initialAction&&!initialOpened.current&&data&&!loading&&!pending){initialOpened.current=true;start(initialAction)}},[data,loading,pending,initialAction]);
  const moveSources=move?.kind==="load"?locations.filter(x=>x.id===depot):move?.kind==="damage"?owned:owned.filter(x=>x.kind==="truck");
  const moveDestinations=move?.kind==="return"?locations.filter(x=>x.id===depot):move?.kind==="load"?trucks.filter(x=>admin||x.id===own):trucks.filter(x=>x.id!==move?.source);
  const canMove=!!move&&!!move.source&&(move.kind==="damage"?!!move.note.trim():!!move.destination&&move.destination!==move.source)&&move.lines.length>0&&move.lines.every(l=>!!l.product&&positive(l.packs)!==null&&positive(l.packs)!<=balance(move.source,l.product).packs)&&new Set(move.lines.map(l=>l.product)).size===move.lines.length;
  const countBalance=count?balance(count.location,count.product):null;
  const canCount=!!count&&!!count.location&&!!count.product&&nonnegative(count.actual)!==null;
  async function submit(req:Pending){
    if(inFlight.current)return;if(driverMode){try{sessionStorage.setItem(storage,JSON.stringify(req))}catch{setError("unknown");return}}inFlight.current=true;setBusy(true);setError(null);setMessage(null);remember(req);
    try{
      const r=await client.rpc(req.type==="move"?"aw_stock_move":"aw_stock_submit_count",req.params);
      if(!ready.current)return;
      if(r.error||r.data!==req.id){
        const code=r.error?.code;
        if(code==="22023"||code==="23514"||code==="42501"||code==="40001"||code==="23505"){
          // Server explicitly rejected the transaction. No blind retry or duplicate write.
          setError(code==="42501"?"denied":code==="40001"||code==="23505"?"conflict":"invalid");remember(null);
        }else setError("unknown");
        return;
      }
      remember(null);setMove(null);setCount(null);setMessage("saved");
      if(req.type==="move"){setSavedMove(req.id);setTab("journal")}else setTab("counts");
      await load();
    }catch{if(ready.current)setError("unknown")}
    finally{inFlight.current=false;if(ready.current)setBusy(false)}
  }
  function sendMove(e:FormEvent){
    e.preventDefault();if(!move||!canMove||pending)return;
    const op:Pending={type:"move",id:move.id,params:{p_id:move.id,p_kind:move.kind,p_source:move.source,p_destination:move.destination||null,p_lines:move.lines.map(l=>({product_id:l.product,packs:positive(l.packs)})),p_note:move.note.trim()}};if(driverMode)setMoveApproval(op);else void submit(op);
  }
  function sendCount(e:FormEvent){
    e.preventDefault();if(!count||!canCount||!countBalance||pending)return;
    void submit({type:"count",id:count.id,params:{p_id:count.id,p_location:count.location,p_product:count.product,p_counted:nonnegative(count.actual),p_expected:countBalance.packs,p_revision:countBalance.revision,p_note:count.note.trim()}});
  }
  async function doReview(){
    if(!review||inFlight.current)return;inFlight.current=true;setBusy(true);setError(null);setMessage(null);
    try{
      const r=await client.rpc(review.kind==="transfer"?"aw_stock_finish_transfer":"aw_stock_review_count",{p_id:review.id,p_accept:review.accept});
      if(!ready.current)return;
      if(r.error||r.data!==review.id){setError(r.error?.code==="40001"?"conflict":r.error?.code==="42501"?"denied":"unknown");return}
      setReview(null);setMessage("saved");await load();
    }catch{if(ready.current)setError("unknown")}
    finally{inFlight.current=false;if(ready.current)setBusy(false)}
  }
  const switchTab=(v:typeof tab)=>{setTab(v);setMove(null);setCount(null);setSearch("");setReview(null);setMessage(null)};
  const shownProducts=products.filter(x=>(x.active||balance(loc,x.id).packs>0)&&(!search||(x.brand+" "+x.name+" "+x.code).toLowerCase().includes(search.toLowerCase())));
  return <section className={s.catalogue}>
    <div className={s.head}><div><h2>{t("Stock et mouvements","المخزون والحركات")}</h2><p>{t("Packs entiers · FIFO par lot","حزم كاملة · FIFO حسب الدفعة")}</p></div><button className={s.secondary} disabled={busy||loading} onClick={()=>{setError(null);setMessage(null);if(!pending){setCount(null);setMove(null)}void load()}}>{t("Actualiser","تحديث")}</button></div>
    <p className={s.notice}>{t("Base de développement. Utilisez uniquement des quantités d’essai. Le stock confirmé est réel dans cette base; aucune vente ni dette créée.","قاعدة تطوير. استعمل كميات اختبار فقط. يتم حفظ المخزون المؤكد فعليًا هنا؛ دون إنشاء مبيعات أو ديون.")}</p>
    {moveApproval&&<div className={dc.overlay} role="dialog" aria-modal="true"><div className={dc.modal}><h2>{t("Confirmer le mouvement","تأكيد الحركة")}</h2><p>{t("Vérifiez la quantité avant de valider.","تحقق من الكمية قبل التأكيد.")}</p><strong>{(moveApproval.params.p_lines as {packs:number}[]).reduce((sum,l)=>sum+l.packs,0)} packs</strong><button className={dc.primary} disabled={busy} onClick={()=>{const op=moveApproval;setMoveApproval(null);void submit(op)}}>{t("Confirmer","تأكيد")}</button><button className={dc.outline} onClick={()=>setMoveApproval(null)}>{t("Retour","رجوع")}</button></div></div>}
    {error&&<div className={s.error} role="alert">{errorText}</div>}{message&&<div className={s.success} role="status">{t("Opération confirmée.","تم تأكيد العملية.")}</div>}
    {pending&&<div className={p.confirm}><strong>{t("Demande en attente de vérification","طلب بانتظار التحقق")}</strong><small>{t("Ne créez pas une deuxième demande. Réessayez avec le même identifiant.","لا تنشئ طلبًا ثانيًا. أعد المحاولة بنفس المعرف.")}</small><button className={s.primary} disabled={busy} onClick={()=>void submit(pending)}>{t("Réessayer la même demande","إعادة نفس الطلب")}</button></div>}
    {loading&&!data?<p className={s.empty}>{t("Chargement…","جارٍ التحميل…")}</p>:data&&<>
    <nav className={p.tabs}>{([{id:"stock",fr:"Stock",ar:"المخزون"},{id:"journal",fr:"Mouvements",ar:"الحركات"},{id:"counts",fr:"Inventaire",ar:"الجرد"}] as const).map(x=><button key={x.id} aria-pressed={tab===x.id} disabled={busy} onClick={()=>switchTab(x.id)}>{t(x.fr,x.ar)}</button>)}</nav>
    {tab==="stock"&&<>
      <div className={st.locationGrid}>{displayLocs.map(x=><button className={st.location} key={x.id} aria-pressed={x.id===loc} disabled={busy} onClick={()=>{setLoc(x.id);setMove(null)}}><small>{x.name}</small><strong>{balances.filter(b=>b.location_id===x.id).reduce((sum,b)=>sum+b.packs,0).toLocaleString("fr-TN")}</strong><span>packs</span></button>)}</div>
      <div className={st.commands}>{(["load","return","transfer","damage"] as Kind[]).map(k=><button key={k} className={k==="load"?s.primary:s.secondary} disabled={busy||!!pending||!trucks.length} onClick={()=>start(k)}>{kindLabel(k)}</button>)}</div>
      {move&&<form className={s.form} onSubmit={sendMove}><h3>{kindLabel(move.kind)}</h3><div className={s.fields}>
        <label className={s.field}>{t("Depuis","من")}<select aria-label={t("Depuis","من")} value={move.source} disabled={busy||!!pending} onChange={e=>setMove({...move,source:e.target.value,destination:move.kind==="transfer"?(trucks.find(x=>x.id!==e.target.value)?.id??""):move.destination,lines:[{key:crypto.randomUUID(),product:"",packs:""}]})}>{moveSources?.map(x=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
        {move.kind!=="damage"&&<label className={s.field}>{t("Vers","إلى")}<select aria-label={t("Vers","إلى")} value={move.destination} disabled={busy||!!pending} onChange={e=>setMove({...move,destination:e.target.value})}>{moveDestinations.map(x=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>}
      </div>
      {driverMode?<><h3>{t("Sélectionner les produits","اختر المنتجات")}</h3><div className={dc.productGrid}>{products.filter(x=>balance(move.source,x.id).packs>0).map(x=>{const item=move.lines.find(l=>l.product===x.id);return <article key={x.id} className={item?dc.productSelected:dc.productCard}><button type="button" className={dc.productSelect} disabled={busy||!!pending||!!moveApproval} aria-pressed={!!item} onClick={()=>{if(!item)setMove({...move,lines:[...move.lines.filter(l=>l.product),{key:crypto.randomUUID(),product:x.id,packs:"1"}]})}}><ProductPhoto src={photos[x.id]} name={productName(x.id)} lang={lang}/><span className={dc.productTitle}><strong>{x.brand}</strong><small>{x.name}</small></span><span className={dc.available}>{balance(move.source,x.id).packs} packs</span></button>{item&&<div className={dc.productControls}><div className={dc.counter}><button type="button" disabled={Number(item.packs)<=1||busy||!!pending||!!moveApproval} onClick={()=>setMove({...move,lines:move.lines.map(l=>l.key===item.key?{...l,packs:String(Math.max(1,Number(l.packs)-1))}:l)})}>−</button><input aria-label={t("Packs","حزم")+" "+x.brand} inputMode="numeric" value={item.packs} disabled={busy||!!pending||!!moveApproval} onChange={e=>setMove({...move,lines:move.lines.map(l=>l.key===item.key?{...l,packs:e.target.value}:l)})}/><button type="button" disabled={Number(item.packs)>=balance(move.source,x.id).packs||busy||!!pending||!!moveApproval} onClick={()=>setMove({...move,lines:move.lines.map(l=>l.key===item.key?{...l,packs:String(Math.min(balance(move.source,x.id).packs,(Number(l.packs)||0)+1))}:l)})}>+</button></div><button type="button" className={dc.remove} disabled={busy||!!pending||!!moveApproval} onClick={()=>setMove({...move,lines:move.lines.filter(l=>l.key!==item.key)})}>{t("Retirer","إزالة")}</button></div>}</article>})}</div></>:<>      <div className={p.lineHead}><strong>{t("Quantités à déplacer","الكميات المراد نقلها")}</strong><button type="button" className={s.secondary} disabled={busy||!!pending||move.lines.length>=100} onClick={()=>setMove({...move,lines:[...move.lines,{key:crypto.randomUUID(),product:"",packs:""}]})}>{t("+ Article","+ منتج")}</button></div>
      {move.lines.map((l,index)=><div key={l.key} className={p.line}><label className={s.field}>{t("Produit","المنتج")}<select aria-label={t("Produit","المنتج")+" "+(index+1)} value={l.product} disabled={busy||!!pending} onChange={e=>setMove({...move,lines:move.lines.map(x=>x.key===l.key?{...x,product:e.target.value}:x)})}><option value="">{t("Choisir…","اختر…")}</option>{products.filter(x=>balance(move.source,x.id).packs>0).map(x=><option key={x.id} value={x.id}>{productName(x.id)} · {balance(move.source,x.id).packs} packs</option>)}</select></label>
      <div className={s.fields}><label className={s.field}>{t("Packs","حزم")}<input aria-label={t("Packs","حزم")+" "+(index+1)} inputMode="numeric" value={l.packs} disabled={busy||!!pending} onChange={e=>setMove({...move,lines:move.lines.map(x=>x.key===l.key?{...x,packs:e.target.value}:x)})} required/></label><div className={p.amount}>{t("Disponible","المتاح")}<strong>{balance(move.source,l.product).packs} packs</strong></div></div><button type="button" className={s.secondary} disabled={busy||!!pending||move.lines.length===1} onClick={()=>setMove({...move,lines:move.lines.filter(x=>x.key!==l.key)})}>{t("Retirer","إزالة")}</button></div>)}
</>}
      <label className={s.field}>{move.kind==="damage"?t("Motif de casse (obligatoire)","سبب الكسر (إجباري)"):t("Note (facultative)","ملاحظة (اختيارية)")}<input value={move.note} maxLength={300} required={move.kind==="damage"} disabled={busy||!!pending} onChange={e=>setMove({...move,note:e.target.value})}/></label>
      {move.kind==="transfer"&&<p className={s.notice}>{t("La destination ne reçoit les packs qu’après confirmation du destinataire.","لا تُضاف الكمية للوجهة حتى يؤكد المستلم.")}</p>}
      <div className={s.actions}><button className={s.primary} disabled={!canMove||busy||!!pending||!!moveApproval} type="submit">{t("Confirmer le mouvement","تأكيد الحركة")}</button><button className={s.secondary} type="button" disabled={busy||!!pending} onClick={()=>{setMove(null);setMoveApproval(null)}}>{t("Fermer","إغلاق")}</button></div></form>}
      <input className={st.search} aria-label={t("Rechercher un produit","بحث عن منتج")} placeholder={t("Rechercher un produit…","ابحث عن منتج…")} value={search} onChange={e=>setSearch(e.target.value)}/>
      <div className={driverMode?dc.productGrid:s.list}>{shownProducts.length===0?<p className={s.empty}>{t("Aucun produit.","لا توجد منتجات.")}</p>:shownProducts.map(x=><article className={driverMode?dc.productCard:s.item} key={x.id}>{driverMode&&<ProductPhoto src={photos[x.id]} name={productName(x.id)} lang={lang}/>}<div className={s.itemMain}><strong>{productName(x.id)}</strong><small>{x.code} · {x.bottles_per_pack} / pack</small></div><div className={st.qty}>{balance(loc,x.id).packs}<small>packs</small></div></article>)}</div>
    </>}
    {tab==="journal"&&<>
      {data.documents.length===0?<p className={s.empty}>{t("Aucun mouvement.","لا توجد حركات.")}</p>:data.documents.map(d=><article key={d.id} className={p.lot+(savedMove===d.id?" "+st.highlight:"")}><div className={p.lineHead}><strong>{kindLabel(d.kind)}</strong><span className={d.status==="applied"?s.badge:s.inactive}>{labelStatus(d.status)}</span></div><small>{dateText(d.created_at)} · {d.id.slice(0,8).toUpperCase()}</small><strong>{locationName(d.source_id)} → {locationName(d.destination_id)}</strong>{d.note&&<small>{d.note}</small>}{d.allocations.map(a=><div className={st.alloc} key={a.lot_number+"-"+a.product_id+"-"+a.packs}><small>{lotLabel(a.lot_number)} · {productName(a.product_id)}</small><strong>{a.packs} packs</strong></div>)}{d.kind==="transfer"&&d.status==="pending"&&(admin||d.destination_id===own)&&<div className={s.actions}><button className={s.primary} disabled={busy||!!pending} onClick={()=>setReview({kind:"transfer",id:d.id,accept:true})}>{t("Réceptionner","استلام")}</button><button className={s.secondary} disabled={busy||!!pending} onClick={()=>setReview({kind:"transfer",id:d.id,accept:false})}>{t("Rejeter","رفض")}</button></div>}</article>)}
    </>}
    {tab==="counts"&&<>
      <button className={s.primary} disabled={busy||!!pending} onClick={()=>setCount({id:crypto.randomUUID(),location:admin?depot:own,product:"",actual:"",note:""})}>{t("+ Comptage","+ جرد")}</button>
      {count&&<form className={s.form} onSubmit={sendCount}><h3>{t("Comptage physique","الجرد الفعلي")}</h3><div className={s.fields}>
        <label className={s.field}>{t("Emplacement","الموقع")}<select aria-label={t("Emplacement","الموقع")} value={count.location} disabled={busy||!!pending} onChange={e=>setCount({...count,location:e.target.value,actual:""})}>{owned.map(x=><option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
        <label className={s.field}>{t("Produit","المنتج")}<select aria-label={t("Produit","المنتج")} value={count.product} disabled={busy||!!pending} onChange={e=>setCount({...count,product:e.target.value,actual:""})}><option value="">{t("Choisir…","اختر…")}</option>{products.map(x=><option key={x.id} value={x.id}>{productName(x.id)}</option>)}</select></label>
        <div className={p.amount}>{t("Stock théorique","المخزون النظري")}<strong>{count.product?countBalance?.packs:"—"}</strong></div>
        <label className={s.field}>{t("Packs comptés","الحزم الموجودة")}<input inputMode="numeric" value={count.actual} disabled={busy||!!pending} onChange={e=>setCount({...count,actual:e.target.value})} required/></label>
      </div><label className={s.field}>{t("Note","ملاحظة")}<input value={count.note} maxLength={300} disabled={busy||!!pending} onChange={e=>setCount({...count,note:e.target.value})}/></label><p className={s.notice}>{t("Le stock ne change qu'après décision de l'administrateur. Un surplus reste à justifier.","لا يتغير المخزون إلا بعد قرار المدير. الزيادة تحتاج لتبرير.")}</p><div className={s.actions}><button className={s.primary} type="submit" disabled={!canCount||busy||!!pending}>{t("Soumettre","إرسال")}</button><button className={s.secondary} type="button" disabled={busy||!!pending} onClick={()=>setCount(null)}>{t("Fermer","إغلاق")}</button></div></form>}
      {data.counts.length===0?<p className={s.empty}>{t("Aucun inventaire.","لا يوجد جرد.")}</p>:data.counts.map(c=><article key={c.id} className={p.lot}><div className={p.lineHead}><strong>{productName(c.product_id)}</strong><span className={c.status==="approved"?s.badge:s.inactive}>{countStatus(c.status)}</span></div><small>{locationName(c.location_id)} · {dateText(c.created_at)}</small><div className={p.total}><span>{t("Théorique / compté","نظري / فعلي")}</span><strong>{c.expected_packs} / {c.counted_packs} packs · {c.counted_packs-c.expected_packs>0?"+":""}{c.counted_packs-c.expected_packs}</strong></div>{c.note&&<small>{c.note}</small>}{admin&&c.status==="submitted"&&<div className={s.actions}><button className={s.primary} disabled={busy||!!pending} onClick={()=>setReview({kind:"count",id:c.id,accept:true})}>{t("Valider","تأكيد")}</button><button className={s.secondary} disabled={busy||!!pending} onClick={()=>setReview({kind:"count",id:c.id,accept:false})}>{t("Rejeter","رفض")}</button></div>}</article>)}
    </>}
    {review&&<div className={st.overlay} role="dialog" aria-modal="true"><div className={st.dialog}><h3>{review.accept?t("Confirmer l’opération ?","تأكيد العملية؟"):t("Confirmer le rejet ?","تأكيد الرفض؟")}</h3><p>{review.kind==="transfer"?review.accept?t("Les packs en transit seront crédités au camion destinataire.","تتم إضافة الحزم للشاحنة المستلمة."):t("Les packs reviennent au camion source; confirmez le retour physique.","تعود الحزم للشاحنة الأصلية؛ أكد الإرجاع الفعلي."):t("Le déficit validé sera retiré selon FIFO; tout surplus reste à justifier.","يُخصم النقص حسب FIFO؛ أما الزيادة فتحتاج إثبات المصدر.")}</p><div className={s.actions}><button className={s.primary} disabled={busy} onClick={()=>void doReview()}>{t("Confirmer","تأكيد")}</button><button className={s.secondary} disabled={busy} onClick={()=>setReview(null)}>{t("Annuler","إلغاء")}</button></div></div></div>}
    {(data.documents.length>=300||data.counts.length>=200)&&<p className={s.notice}>{t("Historique récent limité aux 300 mouvements et 200 comptages.","يعرض آخر 300 حركة و200 جرد.")}</p>}
    </>}
  </section>
}
