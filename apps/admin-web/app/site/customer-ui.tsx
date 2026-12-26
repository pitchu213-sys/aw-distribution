"use client";
import {useEffect,useState,type ReactNode} from "react";
import {formatVolume,publicMoney} from "./website-data";
import type {TrackedOrder} from "./customer-data";
export type WebLang="fr"|"ar";
export function useSiteLanguage(){const [lang,setLang]=useState<WebLang>("fr");useEffect(()=>{if(new URLSearchParams(window.location.search).get("lang")==="ar")setLang("ar")},[]);return {lang,setLang}}
export function CustomerShell({lang,onLang,title,subtitle,children}:{lang:WebLang;onLang:()=>void;title:string;subtitle?:string;children:ReactNode}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 return <div className="aw-account-site" lang={lang} dir={lang==="ar"?"rtl":"ltr"}><header className="aw-account-nav"><a href="/site" className="aw-wordmark"><img src="/aw-icon.svg" width={43} height={43} alt=""/><span><b>AW</b><strong>DISTRIBUTION</strong></span></a><nav><a href="/site">{t("Catalogue","الكتالوج")}</a><a href={"/site/suivi?lang="+lang}>{t("Suivi","التتبع")}</a><button type="button" onClick={onLang}>{t("العربية","FR")}</button></nav></header><main><div className="aw-account-hero"><span>{t("AW Distribution","AW Distribution")}</span><h1>{title}</h1>{subtitle&&<p>{subtitle}</p>}</div>{children}</main><footer>© AW Distribution · <a href="/site">{t("Retour au site","العودة للموقع")}</a></footer></div>
}
const stages=[["pending","En attente","في الانتظار"],["awaiting_confirmation","À confirmer","في انتظار التأكيد"],["confirmed","Confirmée","مؤكد"],["planned","Planifiée","مبرمج"],["in_delivery","En livraison","في التوصيل"],["delivered","Livrée","تم التسليم"]] as const;
export function OrderSummary({order,lang}:{order:TrackedOrder;lang:WebLang}){
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;const idx=stages.findIndex(s=>s[0]===order.status);
 return <article className="aw-account-card aw-tracking-card"><div className="aw-account-row"><div><small>{t("Référence","مرجع الطلب")}</small><h2 dir="ltr">{order.reference}</h2><p>{new Intl.DateTimeFormat(lang==="fr"?"fr-TN":"ar-TN",{dateStyle:"medium",timeStyle:"short",timeZone:"Africa/Tunis"}).format(new Date(order.created_at))}</p></div><span className="aw-account-pill">{idx>=0?t(stages[idx][1],stages[idx][2]):order.status==="cancelled"?t("Annulée","ملغى"):t("À vérifier","للتحقق")}</span></div>
 {order.status!=="cancelled"&&<ol className="aw-order-timeline">{stages.map(([status,fr,ar],i)=><li key={status} data-current={i===idx} data-done={i<idx}><span>{i<idx?"✓":i+1}</span><b>{t(fr,ar)}</b></li>)}</ol>}
 <h3>{t("Détail de la demande","تفاصيل الطلب")}</h3><div className="aw-tracking-lines">{order.items.map((line,i)=><div key={i}><div><b>{line.brand} · {line.name}</b><small>{formatVolume(line.size_ml)} · {line.bottles_per_pack} {t("bouteilles / pack","قارورة / باك")}</small></div><div><strong>{line.quantity} {t("packs","باك")}</strong><small>{line.price_millimes===null?t("À confirmer","للتأكيد"):publicMoney(line.price_millimes)+" / pack"}</small></div></div>)}</div>
 <div className="aw-checkout-summary"><div><span>{t("Date souhaitée","التاريخ المرغوب")}</span><strong>{order.requested_date??t("Au plus tôt","في أقرب وقت")}</strong></div><div><span>{t("Total indicatif","المجموع التقديري")}</span><strong>{order.indicative_total_millimes===null?t("À confirmer","للتأكيد"):publicMoney(order.indicative_total_millimes)}</strong></div></div><p className="aw-order-ok">{t("Livraison gratuite · Prix et date à confirmer par AW Distribution.","التوصيل مجاني · السعر والتاريخ للتأكيد من الشركة.")}</p></article>
}
