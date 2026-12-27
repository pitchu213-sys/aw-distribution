"use client";
import {useCallback,useEffect,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import type {CustomerProfile} from "../site/customer-data";
import Icon from "./driver-icons";
import type {Lang} from "./workspace-data";
import s from "./website.module.css";

type Account=CustomerProfile&{email:string;confirmed:boolean;completed:boolean;disabled:boolean};
type Link={user_id:string;customer_id:string;linked_at:string};
type Candidate={id:string;name:string;phone:string;address:string};
type Action="disable"|"enable"|"delete";
type Audit={id:string;target_email:string;action:Action;actor:string;occurred_at:string};
type Filter="all"|"requested"|"linked"|"active"|"disabled"|"pending";

export default function WebsiteCustomers({client,lang}:{client:SupabaseClient;lang:Lang}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const [accounts,setAccounts]=useState<Account[]>([]),[links,setLinks]=useState<Link[]>([]),[audit,setAudit]=useState<Audit[]>([]),[enabled,setEnabled]=useState<boolean|null>(null);
 const [selected,setSelected]=useState<Account|null>(null),[matches,setMatches]=useState<Candidate[]>([]),[query,setQuery]=useState(""),[filter,setFilter]=useState<Filter>("all");
 const [loading,setLoading]=useState(true),[busy,setBusy]=useState(false),[matchBusy,setMatchBusy]=useState(false),[error,setError]=useState(""),[ok,setOk]=useState(false);
 const [action,setAction]=useState<Action|null>(null),[password,setPassword]=useState(""),[dialogError,setDialogError]=useState(""),[showAudit,setShowAudit]=useState(false);
 const load=useCallback(async()=>{setLoading(true);setError("");try{
  const [a,b,c,d]=await Promise.all([client.rpc("website_admin_accounts"),client.from("website_customer_links").select("user_id,customer_id,linked_at"),client.from("website_settings").select("customer_accounts_enabled").eq("id",1).single(),client.rpc("website_admin_account_audit")]);
  if(a.error||b.error||c.error||d.error)throw Error("load");setAccounts(a.data as Account[]);setLinks(b.data as Link[]);setEnabled(c.data?.customer_accounts_enabled===true);setAudit(d.data as Audit[])
 }catch{setError("load")}finally{setLoading(false)}},[client]);
 useEffect(()=>{void load()},[load]);
 const link=(id:string)=>links.find(l=>l.user_id===id);
 const open=async(p:Account)=>{setSelected(p);setMatches([]);setAction(null);setPassword("");setDialogError("");setError("");if(!p.completed)return;setMatchBusy(true);try{const r=await client.rpc("website_customer_candidates",{p_user:p.user_id});if(r.error)throw Error("candidates");setMatches(r.data as Candidate[])}catch{setDialogError(t("Impossible de charger les fiches.","تعذر تحميل البطاقات."))}finally{setMatchBusy(false)}};
 const close=()=>{if(busy)return;setSelected(null);setAction(null);setPassword("");setDialogError("")};
 const change=(customer:string|null)=>{if(!selected||busy||selected.disabled)return;const candidate=matches.find(m=>m.id===customer);
  if(customer&&(!candidate||!window.confirm(t("Avez-vous vérifié l’identité de "+selected.name+" et confirmé que cette fiche est bien la sienne ?","هل تحققت من هوية "+selected.name+" وتأكدت أن البطاقة تخصه؟"))))return;
  if(!customer&&!window.confirm(t("Dissocier le compte ? La fiche commerciale et les commandes seront conservées.","فصل الحساب؟ ستبقى البطاقة التجارية والطلبات.")))return;
  void (async()=>{setBusy(true);setDialogError("");setOk(false);try{const r=await client.rpc("website_link_customer",{p_user:selected.user_id,p_customer:customer});if(r.error)throw Error("save");setSelected(null);setOk(true);await load()}catch{setDialogError(t("Liaison non confirmée.","لم يتأكد الربط."))}finally{setBusy(false)}})()
 };
 const toggle=()=>{if(enabled===null||busy)return;const next=!enabled;if(!window.confirm(next?t("Ouvrir les inscriptions ?","فتح التسجيل؟"):t("Suspendre les nouvelles inscriptions ? Les comptes existants restent accessibles.","إيقاف التسجيل الجديد؟ الحسابات الحالية تبقى متاحة.")))return;void (async()=>{setBusy(true);setError("");setOk(false);try{const r=await client.from("website_settings").update({customer_accounts_enabled:next}).eq("id",1).select("id");if(r.error||r.data?.length!==1)throw Error("save");setEnabled(next);setOk(true)}catch{setError("save")}finally{setBusy(false)}})()};
 const actionLabel=(a:Action)=>a==="disable"?t("Désactiver le compte","تعطيل الحساب"):a==="enable"?t("Réactiver le compte","إعادة تفعيل الحساب"):t("Supprimer le compte","حذف الحساب");
 const requestAction=(a:Action)=>{setAction(a);setPassword("");setDialogError("")};
 const performAction=async(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();if(!selected||!action||busy||!password)return;setBusy(true);setDialogError("");setOk(false);
  try{const session=await client.auth.getSession();if(session.error||!session.data.session)throw Error("session");
   const response=await fetch("/api/website-account",{method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+session.data.session.access_token},body:JSON.stringify({user:selected.user_id,action,password})});
   const result=await response.json();if(!response.ok)throw Error(result.error||"operation");
   setSelected(null);setAction(null);setOk(true);await load()
  }catch(e){const code=e instanceof Error?e.message:"operation";setDialogError(code==="password"?t("Mot de passe incorrect ou authentification indisponible.","كلمة المرور غير صحيحة أو المصادقة غير متاحة."):code==="session"||code==="forbidden"?t("Session administrateur requise.","جلسة المدير مطلوبة."):t("Opération non confirmée. Actualisez la liste avant de réessayer.","لم تتأكد العملية. حدّث القائمة قبل إعادة المحاولة."))}
  finally{setPassword("");setBusy(false)}
 };
 const status=(a:Account)=>a.disabled?t("Désactivé","معطّل"):!a.confirmed?t("E-mail non confirmé","البريد غير مؤكد"):!a.completed?t("Profil incomplet","الحساب غير مكتمل"):t("Actif","نشط");
 const visible=accounts.filter(a=>(a.name+" "+a.email+" "+a.phone+" "+a.address).toLowerCase().includes(query.trim().toLowerCase())&&(filter==="all"||filter==="requested"&&a.requested_link&&!link(a.user_id)||filter==="linked"&&!!link(a.user_id)||filter==="active"&&!a.disabled&&a.confirmed&&a.completed||filter==="disabled"&&a.disabled||filter==="pending"&&!a.disabled&&(!a.confirmed||!a.completed)));
 const filters:[Filter,string][]=[["all",t("Tous","الكل")],["active",t("Actifs","نشطة")],["disabled",t("Désactivés","معطّلة")],["pending",t("En attente","قيد الانتظار")],["requested",t("À vérifier","للتحقق")],["linked",t("Liés","مربوطة")]];
 return <section className={s.wrap}>
  <header className={s.header}><div><span className={s.eyebrow}><Icon name="users" size={17}/>{t("Site web","الموقع الإلكتروني")}</span><h2>{t("Comptes clients web","حسابات الحرفاء")}</h2></div><button className={s.outline} onClick={()=>void load()} disabled={loading||busy}><Icon name="refresh" size={17}/>{t("Actualiser","تحديث")}</button></header>
  {error&&<p role="alert" className={s.error}>{t("Opération non confirmée. Vérifiez les données et réessayez.","لم تتأكد العملية. تحقق من البيانات وأعد المحاولة.")}</p>}{ok&&<p role="status" className={s.success}>{t("Enregistré.","تم الحفظ.")}</p>}
  <section className={s.form}><div className={s.bar}><span className={s.badge} data-live={enabled===true}>{enabled?t("Inscriptions ouvertes","التسجيل مفتوح"):t("Inscriptions suspendues","التسجيل متوقف")}</span><button className={s.outline} type="button" disabled={loading||busy||enabled===null} onClick={toggle}>{enabled?t("Suspendre les inscriptions","إيقاف التسجيل"):t("Ouvrir les inscriptions","فتح التسجيل")}</button></div>
   <p className={s.note}>{t("La suspension ou la suppression d’un compte web ne supprime ni la fiche commerciale, ni les factures, ni les commandes, ni les créances.","تعطيل حساب الموقع أو حذفه لا يحذف البطاقة التجارية أو الفواتير أو الطلبات أو المتخلدات.")}</p>
   <div className={s.accountStats}><div><small>{t("Inscrits","المسجلون")}</small><strong>{accounts.length}</strong></div><div><small>{t("Actifs","نشطة")}</small><strong>{accounts.filter(a=>!a.disabled&&a.confirmed&&a.completed).length}</strong></div><div><small>{t("Désactivés","معطّلة")}</small><strong>{accounts.filter(a=>a.disabled).length}</strong></div></div>
  </section>
  <label className={s.field}><span>{t("Rechercher","البحث")}</span><input value={query} onChange={e=>setQuery(e.target.value)} placeholder={t("Nom, e-mail ou téléphone","الاسم أو البريد أو الهاتف")}/></label>
  <div className={s.actions}>{filters.map(([f,label])=><button type="button" className={filter===f?s.primary:s.outline} key={f} onClick={()=>setFilter(f)}>{label}</button>)}</div>
  {loading?<p className={s.empty}>{t("Chargement…","جارٍ التحميل…")}</p>:!visible.length?<p className={s.empty}>{t("Aucun compte client à afficher.","لا توجد حسابات حرفاء للعرض.")}</p>:<div className={s.offerList}>{visible.map(a=><article className={s.offer} key={a.user_id}>
    <div><div className={s.actions}><span className={s.badge} data-live={!a.disabled&&a.confirmed&&a.completed} data-disabled={a.disabled}>{status(a)}</span>{link(a.user_id)&&<span className={s.badge}>{t("Lié","مربوط")}</span>}{a.requested_link&&!link(a.user_id)&&<span className={s.badge}>{t("À vérifier","للتحقق")}</span>}</div><h3>{a.name}</h3>{a.completed&&<p dir="ltr">{a.email}</p>}{a.phone&&<p dir="ltr">{a.phone}</p>}<small>{a.address}</small></div>
    <button type="button" className={s.outline} onClick={()=>void open(a)} disabled={busy||matchBusy}>{t("Gérer le compte","إدارة الحساب")}</button></article>)}</div>}
  <section className={s.form}><div className={s.bar}><h3>{t("Journal des comptes","سجل الحسابات")}</h3><button className={s.outline} type="button" onClick={()=>setShowAudit(v=>!v)}>{showAudit?t("Masquer","إخفاء"):t("Afficher","عرض")}</button></div>{showAudit&&(audit.length?<div className={s.offerList}>{audit.map(a=><div key={a.id} className={s.auditRow}><div><b>{actionLabel(a.action)}</b><p dir="ltr">{a.target_email}</p></div><small>{a.actor} · {new Date(a.occurred_at).toLocaleString(lang==="fr"?"fr-TN":"ar-TN",{timeZone:"Africa/Tunis"})}</small></div>)}</div>:<p className={s.empty}>{t("Aucune opération enregistrée.","لا توجد عمليات مسجلة.")}</p>)}</section>
  {selected&&<div className={s.overlay}><section className={s.modal} role="dialog" aria-modal="true" aria-labelledby="account-dialog-title">
    <div className={s.bar}><h3 id="account-dialog-title">{action?actionLabel(action):selected.name}</h3><button type="button" className={s.outline} disabled={busy} onClick={close}>{t("Fermer","إغلاق")}</button></div>
    <p dir="ltr">{selected.email}</p><span className={s.badge} data-disabled={selected.disabled} data-live={!selected.disabled&&selected.completed&&selected.confirmed}>{status(selected)}</span>
    {dialogError&&<p className={s.error} role="alert">{dialogError}</p>}
    {action?<form className={s.confirmAccount} onSubmit={performAction}>
      <p className={action==="delete"?s.error:s.note}>{action==="delete"?t("Suppression définitive du compte de connexion et de sa liaison. Les commandes, factures, créances et fiches commerciales seront conservées.","حذف نهائي لحساب الدخول وربطه. ستبقى الطلبات والفواتير والمتخلدات والبطاقات التجارية."):action==="disable"?t("Le client sera déconnecté et ne pourra plus accéder à son compte jusqu’à sa réactivation.","سيتم إيقاف دخول الحريف إلى حسابه إلى أن تتم إعادة تفعيله."):t("Le client pourra se reconnecter avec son compte.","سيستطيع الحريف الدخول من جديد.")}</p>
      <label className={s.field}><span>{t("Mot de passe administrateur","كلمة مرور المدير")}</span><input type="password" autoComplete="current-password" required maxLength={512} autoFocus value={password} disabled={busy} onChange={e=>setPassword(e.target.value)}/></label>
      <div className={s.actions}><button type="button" className={s.outline} disabled={busy} onClick={()=>{setAction(null);setPassword("");setDialogError("")}}>{t("Annuler","إلغاء")}</button><button type="submit" disabled={busy||!password} className={action==="enable"?s.primary:s.danger}>{busy?t("Patientez…","انتظر…"):actionLabel(action)}</button></div>
    </form>:<>
      <div className={s.accountManage}><button type="button" className={selected.disabled?s.primary:s.outline} disabled={busy} onClick={()=>requestAction(selected.disabled?"enable":"disable")}>{actionLabel(selected.disabled?"enable":"disable")}</button><button type="button" className={s.danger} disabled={busy} onClick={()=>requestAction("delete")}>{actionLabel("delete")}</button></div>
      {selected.completed&&!selected.disabled&&<><h3>{t("Liaison commerciale","الربط التجاري")}</h3><p>{t("Numéro déclaré","الهاتف المصرح به")}: {selected.phone}</p><p>{t("Vérifiez l’identité du client avant d’accepter. Le téléphone est une suggestion, pas une preuve.","تحقق من الهوية قبل القبول. تطابق الهاتف ليس إثباتاً.")}</p>
      {matchBusy?<p>{t("Recherche…","جاري البحث…")}</p>:<>{matches.length===0&&<p>{t("Aucune fiche correspondante.","لا توجد بطاقة مطابقة.")}</p>}{matches.map(c=><div className={s.orderCard} key={c.id}><strong>{c.name}</strong><p>{c.phone} · {c.address}</p><button className={s.primary} type="button" disabled={busy||link(selected.user_id)?.customer_id===c.id} onClick={()=>change(c.id)}>{link(selected.user_id)?.customer_id===c.id?t("Déjà liée","مربوطة"):t("Confirmer la liaison","تأكيد الربط")}</button></div>)}</>}{link(selected.user_id)&&<button type="button" className={s.outline} disabled={busy} onClick={()=>change(null)}>{t("Dissocier le compte","فصل الحساب")}</button>}</>}
    </>}
  </section></div>}
 </section>
}
