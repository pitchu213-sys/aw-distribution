"use client";
import {useCallback,useEffect,useRef,useState,type FormEvent} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import {testEmail,makeIdentityClient,readIdentity,IdentityError,storageKey,type Identity} from "./identity";
import styles from "./identity.module.css";
import Catalogue from "./catalogue";
import Purchases from "./purchases";
import SupplierAccounts from "./supplier-accounts";
import Stock from "./stock";
import Commercial from "./commercial";
import Driver from "./driver";
import Finance from "./finance";
import GlobalFinance from "./global-finance";
import {disablePush} from "./push";

type Language="fr"|"ar";
type View={kind:"loading"|"login"|"unconfigured"|"unavailable"|"denied"}|{kind:"ready";identity:Identity;checkedAt:Date};
export default function Connexion(){
  const [lang,setLang]=useState<Language>("fr");
  const [workspace,setWorkspace]=useState<"access"|"products"|"suppliers"|"purchases"|"stock"|"commercial"|"finance"|"supplierAccounts"|"dashboard"|"expenses"|"settings">("access");
  const [view,setView]=useState<View>({kind:"loading"});
  const [username,setUsername]=useState("");
  const [password,setPassword]=useState("");
  const [busy,setBusy]=useState(false);
  const [error,setError]=useState<"invalid"|"wait"|"signout"|null>(null);
  const client=useRef<SupabaseClient|null>(null);
  const generation=useRef(0);
  const lastAttempt=useRef(0);
  const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;

  const refresh=useCallback(async(c:SupabaseClient)=>{
    const id=++generation.current;
    try{
      const identity=await readIdentity(c);
      if(id!==generation.current)return;
      setView(identity?{kind:"ready",identity,checkedAt:new Date()}:{kind:"login"});
    }catch(e){
      if(id!==generation.current)return;
      setView({kind:e instanceof IdentityError&&e.reason==="not-authorized"?"denied":"unavailable"});
    }
  },[]);

  useEffect(()=>{
    try{const l=sessionStorage.getItem("aw-identity-lang");if(l==="ar"||l==="fr")setLang(l)}catch{}
    const c=makeIdentityClient();
    if(!c){setView({kind:"unconfigured"});return}
    client.current=c;
    let active=true;
    let timer:ReturnType<typeof setTimeout>|undefined;
    const {data:{subscription}}=c.auth.onAuthStateChange((event,session)=>{
      // Do not await another Supabase call from the Auth callback itself.
      if(!active)return;
      if(event==="SIGNED_OUT"){
        generation.current++;
        setView({kind:"login"});
        setWorkspace("access");
        setPassword("");
        return;
      }
      if(session){
        if(timer)clearTimeout(timer);
        timer=setTimeout(()=>{if(active)void refresh(c)},0);
      }
    });
    const onFocus=()=>{if(active&&document.visibilityState==="visible")void refresh(c)};
    window.addEventListener("focus",onFocus);
    document.addEventListener("visibilitychange",onFocus);
    const interval=setInterval(onFocus,30000);
    void refresh(c);
    return()=>{
      active=false; generation.current++; subscription.unsubscribe();
      if(timer)clearTimeout(timer);clearInterval(interval);
      window.removeEventListener("focus",onFocus);document.removeEventListener("visibilitychange",onFocus);
      void c.auth.stopAutoRefresh();
      if(client.current===c)client.current=null;
    };
  },[refresh]);

  const toggleLanguage=()=>{
    const next=lang==="fr"?"ar":"fr";setLang(next);
    try{sessionStorage.setItem("aw-identity-lang",next)}catch{}
  };

  const signIn=async(e:FormEvent<HTMLFormElement>)=>{
    e.preventDefault();
    const c=client.current;
    if(!c||busy)return;
    setError(null);
    if(Date.now()-lastAttempt.current<2000){setError("wait");return}
    lastAttempt.current=Date.now();
    const email=testEmail(username);
    if(!email||!password){setError("invalid");setPassword("");return}
    setBusy(true);
    generation.current++;
    try{
      const result=await c.auth.signInWithPassword({email,password});
      if(result.error||!result.data.session){setError("invalid");setView({kind:"login"});return}
      setView({kind:"loading"});
      await refresh(c);
    }catch{setError("invalid");setView({kind:"login"})}
    finally{setPassword("");setBusy(false)}
  };
  const signOut=async()=>{
    const c=client.current;
    if(!c||busy)return;
    setBusy(true);setError(null);generation.current++;setView({kind:"loading"});
    try{await disablePush(c).catch(()=>{});const {error:e}=await c.auth.signOut({scope:"local"});if(e)throw e;setView({kind:"login"});}
    catch{
      // Clear locally stored demo credentials even if the remote request fails.
      try{window.sessionStorage.removeItem(storageKey)}catch{}
      setError("signout");
      setView({kind:"login"});
    }
    finally{setPassword("");setUsername("");setBusy(false)}
  };

  if(view.kind==="ready"&&view.identity.profile.role==="driver"&&view.identity.trucks.length>0&&client.current)return <Driver key={view.identity.profile.user_id+"-"+view.identity.trucks[0].id} client={client.current} identity={view.identity} lang={lang} onLanguage={toggleLanguage} onSignOut={()=>void signOut()}/>;
  return <div className={styles.shell} dir={lang==="ar"?"rtl":"ltr"} lang={lang}>
    <div className={styles.topbar}>
      <div className={styles.brand}><span className="monogram">AW<span/></span><div><strong>AW Distribution</strong><small>{t("Espace de test sécurisé","فضاء الاختبار الآمن")}</small></div></div>
      <button type="button" className={styles.lang} onClick={toggleLanguage}>{lang==="fr"?"العربية":"FR"}</button>
    </div>
    <main className={styles.content+(view.kind==="ready"&&workspace!=="access"&&(view.identity.profile.role==="admin"||workspace==="stock"||workspace==="commercial")?" "+styles.contentWide:"")}>
      <div className={styles.notice}>{t("Base de développement · données d’essai uniquement. Aucune vente ni facture fiscale réelle.","قاعدة التطوير · بيانات اختبار فقط. دون مبيعات أو فواتير ضريبية حقيقية.")}</div>
      {view.kind==="loading"&&<section className={styles.card} aria-busy="true"><h1>{t("Vérification de la session…","جارٍ التحقق من الجلسة…")}</h1></section>}
      {view.kind==="unconfigured"&&<section className={styles.card}><h1>{t("Configuration requise","الاتصال غير مهيأ")}</h1><p>{t("La connexion à Supabase n'est pas encore configurée sur ce déploiement. Aucun accès réel n'est ouvert.","لم تتم تهيئة Supabase في هذا النشر بعد. لا يمكن الدخول الفعلي.")}</p><a href="/" className={styles.secondary}>{t("Voir la démo fictive","فتح النسخة الافتراضية")}</a></section>}
      {view.kind==="login"&&<section className={styles.card}>
        <div className={styles.heading}><span className={styles.statusDot}/><span>{t("Supabase Auth · comptes de test","Supabase Auth · حسابات اختبار")}</span></div>
        <h1>{t("Connexion","تسجيل الدخول")}</h1>
        <p>{t("Utilisez le compte de test attribué. Le mot de passe est vérifié par Supabase.","استعمل حساب الاختبار المخصص لك. يتحقق Supabase من كلمة المرور.")}</p>
        <form className={styles.form} onSubmit={signIn}>
          <label htmlFor="aw-username">{t("Email du compte de test","بريد حساب الاختبار")}</label>
          <input id="aw-username" value={username} onChange={e=>setUsername(e.target.value)} autoComplete="username" autoCapitalize="none" inputMode="email" spellCheck={false} maxLength={254} required placeholder="nom@exemple.com" disabled={busy} dir="ltr"/>
          <label htmlFor="aw-password">{t("Mot de passe","كلمة المرور")}</label>
          <input id="aw-password" value={password} onChange={e=>setPassword(e.target.value)} autoComplete="current-password" type="password" maxLength={200} required disabled={busy} dir="ltr"/>
          {error&&<p className={styles.error} role="alert">{error==="wait"?t("Veuillez patienter avant de réessayer.","انتظر قليلًا قبل المحاولة."):error==="signout"?t("Session locale effacée. Fermez cet onglet en cas de doute.","مُسحت الجلسة المحلية. أغلق علامة التبويب إذا لزم الأمر."):t("Connexion refusée. Vérifiez vos identifiants de test.","تعذر تسجيل الدخول. تحقق من بيانات حساب الاختبار.")}</p>}
          <button className={styles.primary} disabled={busy} type="submit">{busy?t("Connexion…","جارٍ الاتصال…"):t("Se connecter","دخول")}</button>
        </form>
        <a href="/" className={styles.secondary}>{t("Retour à la démo fictive","العودة إلى النسخة الافتراضية")}</a>
      </section>}
      {(view.kind==="denied"||view.kind==="unavailable")&&<section className={styles.card}><h1>{view.kind==="denied"?t("Accès non autorisé","الدخول غير مسموح"):t("Vérification indisponible","تعذر التحقق")}</h1><p>{t("Aucune donnée n’est affichée. Contactez l’administrateur ou réessayez.","لن تُعرض أي بيانات. اتصل بالمسؤول أو أعد المحاولة.")}</p><div className={styles.actions}><button className={styles.primary} disabled={busy} onClick={()=>{if(client.current){setView({kind:"loading"});void refresh(client.current)}}}>{t("Réessayer","إعادة المحاولة")}</button><button className={styles.secondary} disabled={busy} onClick={signOut}>{t("Se déconnecter","خروج")}</button></div></section>}
      {view.kind==="ready"&&<section className={styles.card}>
        <div className={styles.heading}><span className={styles.statusDot}/><span>{t("Identité vérifiée","تم التحقق من الهوية")}</span></div>
        <div className={styles.welcome}><div><h1>{view.identity.profile.display_name}</h1><p>{view.identity.profile.role==="admin"?t("Administration","الإدارة"):t("Espace chauffeur","فضاء السائق")} · {view.identity.profile.username}</p></div><span className={styles.role}>{view.identity.profile.role==="admin"?t("Admin","مدير"):t("Chauffeur","سائق")}</span></div>
        {view.identity.profile.role==="admin"&&<nav className={styles.workspaceTabs} aria-label={t("Sections de gestion","أقسام الإدارة")}>
          {([{key:"dashboard",fr:"Tableau de bord",ar:"لوحة القيادة"},{key:"access",fr:"Accès",ar:"الصلاحيات"},{key:"products",fr:"Produits",ar:"المنتجات"},{key:"suppliers",fr:"Fournisseurs",ar:"الموردون"},{key:"purchases",fr:"Achats",ar:"المشتريات"},{key:"supplierAccounts",fr:"Comptes fournisseurs",ar:"حسابات الموردين"},{key:"stock",fr:"Stock",ar:"المخزون"},{key:"commercial",fr:"Vente passage",ar:"بيع المستودع"},{key:"finance",fr:"Caisse & véhicules",ar:"الصندوق والشاحنات"},{key:"expenses",fr:"Dépenses",ar:"المصاريف"},{key:"settings",fr:"Paramètres",ar:"الإعدادات"}] as const).map(tab=><button type="button" key={tab.key} aria-pressed={workspace===tab.key} className={workspace===tab.key?styles.tabActive:styles.tab} onClick={()=>setWorkspace(tab.key)}>{t(tab.fr,tab.ar)}</button>)}
        </nav>}
        {view.identity.profile.role==="driver"&&view.identity.trucks.length>0&&<nav className={styles.workspaceTabs}><button className={workspace==="access"?styles.tabActive:styles.tab} onClick={()=>setWorkspace("access")}>{t("Accès","الصلاحيات")}</button><button className={workspace==="stock"?styles.tabActive:styles.tab} onClick={()=>setWorkspace("stock")}>{t("Stock","المخزون")}</button><button className={workspace==="commercial"?styles.tabActive:styles.tab} onClick={()=>setWorkspace("commercial")}>{t("Ventes","المبيعات")}</button></nav>}
        {(workspace==="dashboard"||workspace==="expenses"||workspace==="settings")&&client.current&&view.identity.profile.role==="admin"?<GlobalFinance key={workspace+view.identity.profile.user_id} client={client.current} lang={lang} tab={workspace}/>:workspace==="supplierAccounts"&&client.current&&view.identity.profile.role==="admin"?<SupplierAccounts client={client.current} lang={lang} key={"supplier-"+view.identity.profile.user_id}/>:workspace==="finance"&&client.current&&view.identity.profile.role==="admin"?<Finance client={client.current} key={"finance-"+view.identity.profile.user_id} userId={view.identity.profile.user_id} lang={lang}/>:workspace==="commercial"&&client.current&&(view.identity.profile.role==="admin"||view.identity.trucks.length>0)?<Commercial client={client.current} key={"commercial-"+view.identity.profile.user_id} userId={view.identity.profile.user_id} lang={lang}/>:workspace==="stock"&&client.current?<Stock client={client.current} key={view.identity.profile.user_id} userId={view.identity.profile.user_id} lang={lang}/>:view.identity.profile.role==="admin"&&workspace!=="access"&&client.current?(workspace==="purchases"?<Purchases key={view.identity.profile.user_id} client={client.current} lang={lang}/>:<Catalogue key={workspace+view.identity.profile.user_id} client={client.current} kind={workspace==="suppliers"?"suppliers":"products"} lang={lang}/>):<>
        <h2>{view.identity.profile.role==="admin"?t("Camions autorisés","الشاحنات المسموحة"):t("Votre camion","شاحنتك")}</h2>
        {view.identity.trucks.length===0?<p className={styles.empty}>{t("Aucun camion actuellement affecté.","لا توجد شاحنة محددة حاليًا.")}</p>:<div className={styles.trucks}>{view.identity.trucks.map(truck=><article className={styles.truck} key={truck.id}><div className={styles.truckIcon} aria-hidden><svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round"><path d="M2 4h13v13H2z M15 9h4l3 4v4h-7 M6 17a2 2 0 1 0 0 4 2 2 0 0 0 0-4m12 0a2 2 0 1 0 0 4 2 2 0 0 0 0-4"/></svg></div><div><strong>{truck.name}</strong><small>{truck.code}</small></div><span className={styles.role}>{truck.active?t("Actif","نشطة"):t("Inactif","معطلة")}</span></article>)}</div>}
        <h2>{t("Emplacements autorisés","مواقع التخزين المسموحة")}</h2>
        <div className={styles.locations}>{view.identity.locations.map(l=><div key={l.id}><strong>{l.name}</strong><small>{l.code}</small></div>)}{view.identity.locations.length===0&&<p>{t("Aucun emplacement.","لا توجد مواقع.")}</p>}</div>
        </>}
        <p className={styles.checked}>{t("Dernier contrôle","آخر تحقق")}: {view.checkedAt.toLocaleTimeString(lang==="ar"?"ar-TN":"fr-TN",{timeZone:"Africa/Tunis",hour:"2-digit",minute:"2-digit",second:"2-digit"})}</p>
        <div className={styles.actions}><button className={styles.primary} onClick={()=>{if(client.current)void refresh(client.current)}}>{t("Actualiser les accès","تحديث الصلاحيات")}</button><button className={styles.secondary} disabled={busy} onClick={signOut}>{t("Se déconnecter","تسجيل الخروج")}</button></div>
      </section>}
    </main>
    <footer className={styles.footer}>AW Distribution · {t("Version de développement","نسخة تطوير")}</footer>
  </div>
}
