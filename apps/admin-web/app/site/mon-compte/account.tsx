"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {customerWebsiteClient,readCustomerAccount,myTrackedOrders,type CustomerProfile,type TrackedOrder} from "../customer-data";
import {normalizePhone,publicWebsiteClient,publicMoney} from "../website-data";
import {CustomerShell,OrderSummary,useSiteLanguage} from "../customer-ui";
type Mode="login"|"signup"|"forgot"|"reset";
export default function CustomerAccount(){
 const {lang,setLang}=useSiteLanguage(),t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const clientRef=useRef<SupabaseClient|null>(null);
 const [ready,setReady]=useState(false),[registration,setRegistration]=useState(false),[userEmail,setUserEmail]=useState(""),[profile,setProfile]=useState<CustomerProfile|null>(null),[linked,setLinked]=useState(false),[orders,setOrders]=useState<TrackedOrder[]>([]),[opened,setOpened]=useState<string|null>(null);
 const [mode,setMode]=useState<Mode>("login"),[email,setEmail]=useState(""),[password,setPassword]=useState(""),[name,setName]=useState(""),[phone,setPhone]=useState(""),[address,setAddress]=useState(""),[requestLink,setRequestLink]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(""),[message,setMessage]=useState("");
 const [editing,setEditing]=useState(false);const generation=useRef(0);
 const load=async(c:SupabaseClient)=>{const gen=++generation.current;setError("");setReady(false);
  try{
   const session=await c.auth.getSession();if(session.error||!session.data.session){if(gen===generation.current){setUserEmail("");setProfile(null);setOrders([])}return}
   const result=await c.auth.getUser();if(result.error||!result.data.user?.email)throw Error("auth");
   // Reject active staff sessions in this public space. Database also rejects any staff profile.
   const staff=await c.from("profiles").select("user_id").eq("user_id",result.data.user.id).maybeSingle();
   if(staff.error)throw Error("auth");
   if(staff.data){await c.auth.signOut({scope:"local"});if(gen===generation.current){setError("staff");setUserEmail("");setProfile(null)}return}
   const p=await readCustomerAccount(c);if(gen!==generation.current)return;setUserEmail(result.data.user.email);setProfile(p);
   if(p){
    setName(p.name);setPhone(p.phone);setAddress(p.address);setRequestLink(p.requested_link);
    const [link,data]=await Promise.all([c.from("website_customer_links").select("linked_at").eq("user_id",p.user_id).maybeSingle(),myTrackedOrders(c)]);
    if(gen!==generation.current)return;if(link.error)throw Error("auth");setLinked(!!link.data);setOrders(data)
   }else{setOrders([]);setLinked(false);setEditing(true)}
  }catch{if(gen===generation.current)setError("load")}finally{if(gen===generation.current)setReady(true)}
 };
 useEffect(()=>{
  const c=customerWebsiteClient();clientRef.current=c;const anon=publicWebsiteClient();if(anon)void anon.from("website_settings").select("customer_accounts_enabled").eq("id",1).single().then(r=>{if(!r.error)setRegistration(r.data?.customer_accounts_enabled===true)});
  if(!c){setError("load");setReady(true);return}
  let mounted=true;const {data:{subscription}}=c.auth.onAuthStateChange((event)=>{if(!mounted)return;if(event==="PASSWORD_RECOVERY"){setMode("reset");setReady(true)}else if(event==="SIGNED_OUT"){generation.current++;setUserEmail("");setProfile(null);setOrders([]);setReady(true)}else if(event==="SIGNED_IN"||event==="INITIAL_SESSION"){setTimeout(()=>{if(mounted)void load(c)},0)}});
  void load(c);return()=>{mounted=false;generation.current++;subscription.unsubscribe()};
 },[]);
 const execute=async(work:()=>Promise<void>)=>{if(busy)return;setBusy(true);setMessage("");setError("");try{await work()}catch(e){setError(e instanceof Error?e.message:"auth")}finally{setBusy(false)}};
 const authSubmit=(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();const c=clientRef.current;if(!c)return;void execute(async()=>{
  if(mode==="signup"){if(!registration)throw Error("disabled");const r=await c.auth.signUp({email:email.trim(),password,options:{emailRedirectTo:location.origin+"/site/mon-compte"}});if(r.error)throw Error("signup");setPassword("");if(!r.data.session){setMessage(t("Vérifiez votre e-mail pour confirmer le compte, puis connectez-vous.","تحقق من بريدك لتأكيد الحساب ثم سجل الدخول."));setMode("login")}else await load(c)}
  else if(mode==="login"){const r=await c.auth.signInWithPassword({email:email.trim(),password});setPassword("");if(r.error)throw Error("login");await load(c)}
  else if(mode==="forgot"){const r=await c.auth.resetPasswordForEmail(email.trim(),{redirectTo:location.origin+"/site/mon-compte"});if(r.error)throw Error("recover");setMessage(t("Si le compte existe, consultez votre e-mail.","إن كان الحساب موجوداً، تحقق من بريدك الإلكتروني."));setMode("login")}
  else{const r=await c.auth.updateUser({password});setPassword("");if(r.error)throw Error("recover");setMode("login");setMessage(t("Mot de passe modifié.","تم تغيير كلمة المرور."));await load(c)}
 })};
 const save=(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();const c=clientRef.current;if(!c)return;void execute(async()=>{
  const normalized=normalizePhone(phone);if(!/^\d{8}$/.test(normalized)||name.trim().length<2)throw Error("invalid");
  const r=await c.rpc("website_save_customer_profile",{p_name:name.trim(),p_phone:normalized,p_address:address.trim(),p_requested_link:requestLink});if(r.error)throw Error(r.error.message==="LINKED_PHONE"?"linkedPhone":r.error.message==="REGISTRATION_DISABLED"?"disabled":"profile");
  setEditing(false);await load(c);setMessage(t("Profil enregistré.","تم حفظ الحساب."));
 })};
 const errors:Record<string,string>={load:t("Impossible de charger le compte.","تعذر تحميل الحساب."),auth:t("Session indisponible.","الجلسة غير متاحة."),staff:t("Les comptes équipe utilisent l'espace administration.","حسابات الفريق تستعمل فضاء الإدارة."),signup:t("Inscription non confirmée. Vérifiez vos informations et réessayez.","لم يتأكد التسجيل. تحقق من معلوماتك وأعد المحاولة."),login:t("Identifiants incorrects ou e-mail non confirmé.","المعلومات غير صحيحة أو البريد غير مؤكد."),recover:t("Demande non confirmée. Réessayez plus tard.","لم تتأكد العملية. أعد المحاولة لاحقاً."),disabled:t("Les nouvelles inscriptions sont suspendues.","التسجيل الجديد متوقف حالياً."),invalid:t("Vérifiez le nom et le téléphone.","تحقق من الاسم والهاتف."),linkedPhone:t("Pour changer un téléphone lié, contactez AW Distribution.","لتغيير الهاتف المرتبط اتصل بالشركة."),profile:t("Profil non enregistré. Vérifiez que votre e-mail est confirmé.","لم يتم حفظ الحساب. تحقق من تأكيد البريد.")};
 return <CustomerShell lang={lang} onLang={()=>setLang(lang==="fr"?"ar":"fr")} title={t("Mon compte","حسابي")} subtitle={t("Vos coordonnées et vos demandes, réunies au même endroit.","معلوماتك وطلباتك في مكان واحد.")}>
 {message&&<p className="aw-order-ok" role="status">{message}</p>}{error&&<p className="aw-order-warning" role="alert">{errors[error]??errors.auth}</p>}
 {!ready?<div className="aw-account-card">{t("Chargement…","جارٍ التحميل…")}</div>:!userEmail||mode==="reset"?<section className="aw-account-card aw-account-login">
 <h2>{mode==="signup"?t("Créer un compte","إنشاء حساب"):mode==="forgot"?t("Mot de passe oublié","نسيت كلمة المرور"):mode==="reset"?t("Nouveau mot de passe","كلمة مرور جديدة"):t("Se connecter","تسجيل الدخول")}</h2>
 <form className="aw-account-form" onSubmit={authSubmit}>{mode!=="reset"&&<label>{t("Adresse e-mail","البريد الإلكتروني")}<input value={email} onChange={e=>setEmail(e.target.value)} type="email" autoComplete="email" maxLength={254} required disabled={busy}/></label>}{mode!=="forgot"&&<label>{t("Mot de passe","كلمة المرور")}<input value={password} onChange={e=>setPassword(e.target.value)} type="password" minLength={mode==="signup"||mode==="reset"?8:1} maxLength={128} autoComplete={mode==="login"?"current-password":"new-password"} required disabled={busy}/></label>}<button className="aw-account-button" type="submit" disabled={busy||mode==="signup"&&!registration}>{busy?t("Patientez…","انتظر…"):mode==="signup"?t("Créer mon compte","إنشاء حسابي"):mode==="forgot"?t("Envoyer le lien","إرسال الرابط"):mode==="reset"?t("Enregistrer","حفظ"):t("Connexion","دخول")}</button></form>
 <div className="aw-account-links">{mode!=="login"&&<button className="aw-account-secondary" onClick={()=>{setMode("login");setError("")}}>{t("Connexion","دخول")}</button>}{mode==="login"&&registration&&<button className="aw-account-secondary" onClick={()=>{setMode("signup");setError("")}}>{t("Créer un compte","إنشاء حساب")}</button>}{mode==="login"&&<button className="aw-account-secondary" onClick={()=>setMode("forgot")}>{t("Mot de passe oublié","نسيت كلمة المرور")}</button>}</div>
 {!registration&&<p className="aw-account-note">{t("Les nouvelles inscriptions sont temporairement fermées. Vous pouvez toujours commander sans compte.","التسجيل الجديد متوقف مؤقتاً، ويمكنك دائماً الطلب دون حساب.")}</p>}
 <a href={"/site/suivi?lang="+lang}>{t("Suivre une commande sans compte","تتبع طلب دون حساب")}</a><a href="/site">{t("Continuer sans compte","المتابعة دون حساب")}</a>
 </section>:<>
 <section className="aw-account-card"><div className="aw-account-row"><div><small>{userEmail}</small><h2>{profile?profile.name:t("Compléter mon profil","إكمال الحساب")}</h2></div><button className="aw-account-secondary" onClick={()=>{const c=clientRef.current;if(c)void execute(async()=>{await c.auth.signOut({scope:"local"});setUserEmail("");setProfile(null);setOrders([]);setMode("login")})}}>{t("Déconnexion","خروج")}</button></div>
 {linked?<span className="aw-account-pill">{t("Compte lié par AW Distribution","الحساب مربوط من طرف الشركة")}</span>:profile?.requested_link?<span className="aw-account-pill">{t("Liaison à vérifier par AW","الربط ينتظر تحقق الشركة")}</span>:null}
 {editing||!profile?<form className="aw-account-form" onSubmit={save}><label>{t("Nom / commerce","الاسم / المحل")}<input required minLength={2} maxLength={100} value={name} onChange={e=>setName(e.target.value)} disabled={busy}/></label><label>{t("Téléphone","الهاتف")}<input type="tel" required maxLength={20} value={phone} onChange={e=>setPhone(e.target.value)} disabled={busy||linked}/></label><label>{t("Adresse (facultative)","العنوان (اختياري)")}<textarea rows={2} maxLength={300} value={address} onChange={e=>setAddress(e.target.value)} disabled={busy}/></label>{!linked&&<label className="aw-account-checkbox"><input type="checkbox" checked={requestLink} onChange={e=>setRequestLink(e.target.checked)}/><span>{t("Je suis déjà client AW Distribution et je souhaite faire vérifier la liaison de mon compte.","أنا حريف لدى الشركة وأطلب التحقق من ربط حسابي ببطاقتي.")}</span></label>}<div className="aw-account-actions"><button className="aw-account-button" type="submit" disabled={busy}>{t("Enregistrer","حفظ")}</button>{profile&&<button type="button" className="aw-account-secondary" onClick={()=>setEditing(false)}>{t("Annuler","إلغاء")}</button>}</div></form>:<><p>{profile.phone} · {profile.address||t("Adresse non renseignée","العنوان غير مدخل")}</p><button type="button" className="aw-account-secondary" onClick={()=>setEditing(true)}>{t("Modifier mes coordonnées","تعديل معلوماتي")}</button></>}
 </section>
 {profile&&<section className="aw-account-list"><div className="aw-account-row"><h2>{t("Mes commandes","طلباتي")}</h2><button className="aw-account-secondary" onClick={()=>{if(clientRef.current)void load(clientRef.current)}}>{t("Actualiser","تحديث")}</button></div>{orders.length===0&&<div className="aw-account-card"><p>{t("Aucune commande associée. Vous pouvez ajouter une commande précédente depuis son lien privé de suivi.","لا توجد طلبات مرتبطة. يمكنك إضافة طلب سابق من رابط تتبعه الخاص.")}</p></div>}{orders.map(o=><div key={o.reference}><button className="aw-order-toggle" onClick={()=>setOpened(opened===o.reference?null:o.reference)}><span><b dir="ltr">{o.reference}</b><small>{o.total_packs} {t("packs","باك")} · {o.indicative_total_millimes===null?t("À confirmer","للتأكيد"):publicMoney(o.indicative_total_millimes)}</small></span><span>{opened===o.reference?"−":"+"}</span></button>{opened===o.reference&&<OrderSummary order={o} lang={lang}/>}</div>)}<a className="aw-account-button" href="/site">{t("Nouvelle demande","طلب جديد")} ↗</a><a className="aw-account-secondary" href={"/site/suivi?lang="+lang}>{t("Ajouter une commande par son lien privé","إضافة طلب عبر رابطه الخاص")}</a></section>}
 </>}
 </CustomerShell>
}
