"use client";
import {useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {customerWebsiteClient,readCustomerAccount,myTrackedOrders,type CustomerProfile,type TrackedOrder} from "../customer-data";
import {normalizePhone,publicWebsiteClient,publicMoney} from "../website-data";
import {CustomerShell,OrderSummary,useSiteLanguage} from "../customer-ui";
type Mode="login"|"signup"|"verify"|"forgot"|"reset";
export default function CustomerAccount(){
 const {lang,setLang}=useSiteLanguage(),t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 const clientRef=useRef<SupabaseClient|null>(null);
 const [ready,setReady]=useState(false),[registration,setRegistration]=useState(false),[userEmail,setUserEmail]=useState(""),[profile,setProfile]=useState<CustomerProfile|null>(null),[linked,setLinked]=useState(false),[orders,setOrders]=useState<TrackedOrder[]>([]),[opened,setOpened]=useState<string|null>(null);
 const [mode,setMode]=useState<Mode>("login"),[email,setEmail]=useState(""),[password,setPassword]=useState(""),[name,setName]=useState(""),[phone,setPhone]=useState(""),[address,setAddress]=useState(""),[requestLink,setRequestLink]=useState(false),[busy,setBusy]=useState(false),[error,setError]=useState(""),[message,setMessage]=useState("");
 const [editing,setEditing]=useState(false);const generation=useRef(0);
 const [verifyEmail,setVerifyEmail]=useState(""),[resendWait,setResendWait]=useState(0);
 const verifyHeading=useRef<HTMLHeadingElement|null>(null);
 useEffect(()=>{if(mode==="verify"&&!userEmail&&ready){verifyHeading.current?.focus({preventScroll:true});verifyHeading.current?.scrollIntoView({block:"start",behavior:"auto"})}},[mode,userEmail,ready]);
 useEffect(()=>{if(resendWait<=0)return;const timer=window.setTimeout(()=>setResendWait(v=>Math.max(0,v-1)),1000);return()=>window.clearTimeout(timer)},[resendWait]);
 const showVerification=(address:string,wait:number)=>{setVerifyEmail(address);setPassword("");setError("");setMessage("");setResendWait(wait);setMode("verify")};
 const returnTo=(next:Mode)=>{setMode(next);setError("");setMessage("");setPassword("")};
 const load=async(c:SupabaseClient)=>{const gen=++generation.current;setError("");setReady(false);
  try{
   const session=await c.auth.getSession();if(session.error||!session.data.session){if(gen===generation.current){setUserEmail("");setProfile(null);setOrders([])}return}
   const result=await c.auth.getUser();if(result.error||!result.data.user?.email){if(gen===generation.current){await c.auth.signOut({scope:"local"});setUserEmail("");setProfile(null);setOrders([]);setMode("login");setError("inactive");setReady(true)}return}
   // Reject active staff sessions in this public space. Database also rejects any staff profile.
   const staff=await c.from("profiles").select("user_id").eq("user_id",result.data.user.id).maybeSingle();
   if(staff.error)throw Error("auth");
   if(staff.data){await c.auth.signOut({scope:"local"});if(gen===generation.current){setError("staff");setUserEmail("");setProfile(null)}return}
   const access=await c.rpc("website_customer_access");if(gen!==generation.current)return;if(access.error)throw Error("load");
   if(access.data!==true){await c.auth.signOut({scope:"local"});setUserEmail("");setProfile(null);setOrders([]);setMode("login");setError("inactive");setReady(true);return}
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
  void load(c);
  const check=async()=>{if(!mounted||document.visibilityState!=="visible")return;const session=await c.auth.getSession();if(!mounted||!session.data.session)return;const a=await c.rpc("website_customer_access");if(mounted&&!a.error&&a.data!==true){await c.auth.signOut({scope:"local"});if(mounted){setUserEmail("");setProfile(null);setOrders([]);setMode("login");setError("inactive");setReady(true)}}};
  const timer=window.setInterval(()=>void check(),30000);document.addEventListener("visibilitychange",check);
  return()=>{mounted=false;generation.current++;subscription.unsubscribe();window.clearInterval(timer);document.removeEventListener("visibilitychange",check)};
 },[]);
 const execute=async(work:()=>Promise<void>)=>{if(busy)return;setBusy(true);setMessage("");setError("");try{await work()}catch(e){setError(e instanceof Error?e.message:"auth")}finally{setBusy(false)}};
 const authSubmit=(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();const c=clientRef.current;if(!c)return;void execute(async()=>{
  if(mode==="signup"){if(!registration)throw Error("disabled");const address=email.trim();const r=await c.auth.signUp({email:address,password,options:{emailRedirectTo:location.origin+"/site/mon-compte"}});if(r.error)throw Error("signup");setPassword("");if(!r.data.session)showVerification(address,60);else{setMode("login");await load(c)}}
  else if(mode==="login"){const address=email.trim();const r=await c.auth.signInWithPassword({email:address,password});setPassword("");if(r.error){if(r.error.code==="user_banned")throw Error("inactive");if(r.error.code==="email_not_confirmed"){showVerification(address,0);return}throw Error("login")}await load(c)}
  else if(mode==="forgot"){const r=await c.auth.resetPasswordForEmail(email.trim(),{redirectTo:location.origin+"/site/mon-compte"});if(r.error)throw Error("recover");setMessage(t("Si le compte existe, consultez votre e-mail.","إن كان الحساب موجوداً، تحقق من بريدك الإلكتروني."));setMode("login")}
  else if(mode==="reset"){const r=await c.auth.updateUser({password});setPassword("");if(r.error)throw Error("recover");setMode("login");setMessage(t("Mot de passe modifié.","تم تغيير كلمة المرور."));await load(c)}
 })};
 const resendConfirmation=()=>{const c=clientRef.current;if(!c||!verifyEmail||resendWait>0||busy)return;void execute(async()=>{
  setResendWait(60);
  const r=await c.auth.resend({type:"signup",email:verifyEmail,options:{emailRedirectTo:location.origin+"/site/mon-compte"}});
  if(r.error)throw Error("resend");
  setMessage(t("Demande de renvoi prise en compte. Vérifiez votre boîte mail.","تم طلب إعادة الإرسال. تحقق من بريدك الإلكتروني."));
 })};
 const save=(e:FormEvent<HTMLFormElement>)=>{e.preventDefault();const c=clientRef.current;if(!c)return;void execute(async()=>{
  const normalized=normalizePhone(phone);if(!/^\d{8}$/.test(normalized)||name.trim().length<2)throw Error("invalid");
  const r=await c.rpc("website_save_customer_profile",{p_name:name.trim(),p_phone:normalized,p_address:address.trim(),p_requested_link:requestLink});if(r.error)throw Error(r.error.message==="LINKED_PHONE"?"linkedPhone":r.error.message==="REGISTRATION_DISABLED"?"disabled":"profile");
  setEditing(false);await load(c);setMessage(t("Profil enregistré.","تم حفظ الحساب."));
 })};
 const errors:Record<string,string>={inactive:t("Votre compte ou votre session n’est plus actif. Contactez AW Distribution si nécessaire.","حسابك أو جلستك لم تعد نشطة. تواصل مع الشركة عند الحاجة."),load:t("Impossible de charger le compte.","تعذر تحميل الحساب."),auth:t("Session indisponible.","الجلسة غير متاحة."),staff:t("Les comptes équipe utilisent l'espace administration.","حسابات الفريق تستعمل فضاء الإدارة."),signup:t("Inscription non confirmée. Vérifiez vos informations et réessayez.","لم يتأكد التسجيل. تحقق من معلوماتك وأعد المحاولة."),login:t("Identifiants incorrects ou e-mail non confirmé.","المعلومات غير صحيحة أو البريد غير مؤكد."),recover:t("Demande non confirmée. Réessayez plus tard.","لم تتأكد العملية. أعد المحاولة لاحقاً."),resend:t("Le renvoi n’a pas pu être confirmé. Patientez avant de réessayer.","لم تتأكد إعادة الإرسال. انتظر قليلاً ثم أعد المحاولة."),disabled:t("Les nouvelles inscriptions sont suspendues.","التسجيل الجديد متوقف حالياً."),invalid:t("Vérifiez le nom et le téléphone.","تحقق من الاسم والهاتف."),linkedPhone:t("Pour changer un téléphone lié, contactez AW Distribution.","لتغيير الهاتف المرتبط اتصل بالشركة."),profile:t("Profil non enregistré. Vérifiez que votre e-mail est confirmé.","لم يتم حفظ الحساب. تحقق من تأكيد البريد.")};
 return <CustomerShell lang={lang} onLang={()=>setLang(lang==="fr"?"ar":"fr")} title={t("Mon compte","حسابي")} subtitle={t("Vos coordonnées et vos demandes, réunies au même endroit.","معلوماتك وطلباتك في مكان واحد.")}>
 {mode!=="verify"&&message&&<p className="aw-order-ok" role="status">{message}</p>}{mode!=="verify"&&error&&<p className="aw-order-warning" role="alert">{errors[error]??errors.auth}</p>}
 {!ready?<div className="aw-account-card">{t("Chargement…","جارٍ التحميل…")}</div>:mode==="verify"&&!userEmail?<section className="aw-account-card aw-account-login aw-account-verify" aria-labelledby="aw-verify-heading">
 <span className="aw-verify-icon" aria-hidden="true">✉</span>
 <div className="aw-verify-intro"><span className="aw-account-pill">{t("Activation du compte","تفعيل الحساب")}</span>
 <h2 id="aw-verify-heading" ref={verifyHeading} tabIndex={-1}>{t("Vérifiez votre e-mail !","تحقق من بريدك الإلكتروني!")}</h2>
 <p>{t("Votre inscription doit être confirmée avant de pouvoir vous connecter.","يجب تأكيد التسجيل قبل أن تتمكن من الدخول إلى حسابك.")}</p></div>
 <div className="aw-verify-address"><small>{t("Adresse renseignée","البريد الإلكتروني المدخل")}</small><strong dir="ltr">{verifyEmail}</strong></div>
 <ol className="aw-verify-steps"><li><span aria-hidden="true">1</span><div><b>{t("Ouvrez votre boîte mail","افتح بريدك الإلكتروني")}</b><p>{t("Cherchez le message de confirmation d’AW Distribution. Vérifiez aussi les courriers indésirables (spam).","ابحث عن رسالة التأكيد من AW Distribution، وتفقد البريد غير المرغوب فيه (Spam) أيضاً.")}</p></div></li><li><span aria-hidden="true">2</span><div><b>{t("Cliquez sur le lien de confirmation","اضغط على رابط التأكيد")}</b><p>{t("Vous pourrez ensuite vous connecter et compléter votre profil.","بعدها يمكنك تسجيل الدخول وإكمال معلومات حسابك.")}</p></div></li></ol>
 {message&&<p className="aw-order-ok" role="status">{message}</p>}{error&&<p className="aw-order-warning" role="alert">{errors[error]??errors.auth}</p>}
 <button className="aw-account-button" type="button" disabled={busy} onClick={()=>returnTo("login")}>{t("J’ai confirmé mon e-mail · Me connecter","أكدت بريدي الإلكتروني · تسجيل الدخول")}</button>
 <button className="aw-account-secondary" type="button" disabled={busy||resendWait>0} onClick={resendConfirmation}>{busy?t("Patientez…","انتظر…"):resendWait>0?t("Renvoyer le lien dans "+resendWait+" s","إعادة إرسال الرابط بعد "+resendWait+" ث"):t("Renvoyer le lien de confirmation","إعادة إرسال رابط التأكيد")}</button>
 {registration&&<button className="aw-verify-change" type="button" disabled={busy} onClick={()=>returnTo("signup")}>{t("Modifier mon adresse e-mail","تغيير عنوان بريدي الإلكتروني")}</button>}
 <a href="/site">{t("Continuer sans compte","المتابعة دون حساب")}</a>
 </section>:!userEmail||mode==="reset"?<section className="aw-account-card aw-account-login">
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
