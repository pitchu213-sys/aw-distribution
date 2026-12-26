"use client";

import { useEffect, useRef, useState } from "react";

type Lang = "fr" | "ar";
type Audience = "pro" | "home";
type Brand = { id: string; name: string; ar: string; color: string; ink: string; image?: string };

// Public, intentionally limited preview catalogue. Never import internal stock or tariffs.
const brands: Brand[] = [
  { id: "marwa", name: "Marwa", ar: "مروى", color: "#e0edf7", ink: "#1a4e7a" },
  { id: "meliti", name: "Meliti", ar: "مليتي", color: "#e4f2ec", ink: "#1c6956" },
  { id: "tijen", name: "Tijen", ar: "تيجان", color: "#f3eadc", ink: "#826741" },
  { id: "jannet", name: "Jannet", ar: "جنات", color: "#e1eff7", ink: "#2b6584" },
];
const phoneDisplay = "29 925 591";
const phone = "21629925591";
const wa = (message: string) => "https://wa.me/" + phone + "?text=" + encodeURIComponent(message);

type Cart = Record<string, number>;
export default function Landing() {
  const [lang, setLang] = useState<Lang>("fr");
  const [audience, setAudience] = useState<Audience>("pro");
  const [cart, setCart] = useState<Cart>({});
  const [area, setArea] = useState("");
  const [details, setDetails] = useState("");
  const [query, setQuery] = useState("");
  const [menu, setMenu] = useState(false);
  const [cartOpen, setCartOpen] = useState(false);
  const dialog = useRef<HTMLDialogElement>(null);
  const site = useRef<HTMLDivElement>(null);
  const t = (fr: string, ar: string) => lang === "fr" ? fr : ar;
  const count = Object.values(cart).reduce((sum, n) => sum + n, 0);
  const chosen = brands.filter(b => (cart[b.id] ?? 0) > 0);
  const filtered = brands.filter(b => (b.name + " " + b.ar).toLocaleLowerCase().includes(query.trim().toLocaleLowerCase()));
  const contact = wa(t("Bonjour AW Distribution, je souhaite obtenir des renseignements sur vos produits et services.", "مرحبا AW Distribution، أود الاستفسار عن منتجاتكم وخدماتكم."));
  const quoteMessage = [
    t("Bonjour AW Distribution, je souhaite demander une commande :", "مرحبا AW Distribution، أود طلب البضاعة التالية:"),
    t("Profil : ", "نوع الحريف: ") + (audience === "pro" ? t("Professionnel", "مهني") : t("Particulier", "فرد")),
    ...chosen.map(b => "- " + b.name + " : " + cart[b.id] + " " + t("pack(s)", "باك")),
    ...(area.trim() ? [t("Zone : ", "المنطقة: ") + area.trim()] : []),
    ...(details.trim() ? [t("Formats / précisions : ", "الأحجام / التفاصيل: ") + details.trim()] : []),
    t("Merci de confirmer les formats, les prix, la disponibilité et les modalités de livraison.", "يرجى تأكيد الأحجام والأسعار والتوفر وإمكانية التوصيل."),
  ].join("\n");
  useEffect(() => {
    if (cartOpen && !dialog.current?.open) dialog.current?.showModal();
    if (!cartOpen && dialog.current?.open) dialog.current?.close();
    if (!cartOpen) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => { document.body.style.overflow = previousOverflow; };
  }, [cartOpen]);
  useEffect(() => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches || !("IntersectionObserver" in window)) return;
    const elements = site.current?.querySelectorAll<HTMLElement>("[data-reveal]");
    if (!elements) return;
    const observer = new IntersectionObserver(entries => {
      for (const entry of entries) if (entry.isIntersecting) {
        (entry.target as HTMLElement).dataset.revealState = "visible";
        observer.unobserve(entry.target);
      }
    }, { threshold: 0.08, rootMargin: "0px 0px -4% 0px" });
    elements.forEach(el => {
      if (el.dataset.revealState === "visible" || el.getBoundingClientRect().top < window.innerHeight * 0.92) {
        el.dataset.revealState = "visible";
      } else {
        el.dataset.revealState = "waiting";
        observer.observe(el);
      }
    });
    return () => {
      observer.disconnect();
      elements.forEach(el => { if (el.dataset.revealState === "waiting") delete el.dataset.revealState; });
    };
  }, [query, lang]);
  function change(id: string, delta: number) {
    setCart(old => ({...old, [id]: Math.max(0, Math.min(9999, (old[id] ?? 0) + delta))}));
  }
  function chooseAudience(value: Audience) {
    setAudience(value);
    document.getElementById("catalogue")?.scrollIntoView({behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth"});
  }
  const navLinks = [
    {href:"#catalogue", text:t("Nos marques","العلامات")},
    {href:"#services", text:t("Nos services","خدماتنا")},
    {href:"#contact", text:t("Contact","اتصل بنا")},
  ];
  return (
    <div ref={site} className="aw-site" data-has-cart={count > 0} lang={lang} dir={lang === "ar" ? "rtl" : "ltr"}>
      <a className="aw-skip" href="#catalogue">{t("Aller au catalogue","انتقل إلى الكتالوج")}</a>
      <div className="aw-nav-wrap">
        <div className="aw-nav">
          <a href="#accueil" className="aw-wordmark" aria-label="AW Distribution">
            <img src="/aw-icon.svg" alt="" width={47} height={47} />
            <span><b>AW</b><strong>DISTRIBUTION</strong></span>
          </a>
          <nav className={menu ? "aw-links aw-links-open" : "aw-links"} aria-label={t("Navigation du site","قائمة الموقع")}>
            {navLinks.map(l => <a key={l.href} href={l.href} onClick={()=>setMenu(false)}>{l.text}</a>)}
          </nav>
          <div className="aw-nav-actions">
            <button type="button" className="aw-language" aria-label={t("Afficher en arabe","العرض بالفرنسية")} onClick={()=>setLang(lang==="fr"?"ar":"fr")}>{t("العربية", "FR")}</button>
            <a className="aw-team" href="/connexion">{t("Espace équipe","فضاء الفريق")} <span aria-hidden>↗</span></a>
            <button type="button" className="aw-cart-trigger" onClick={()=>setCartOpen(true)} aria-label={t("Ouvrir ma demande","افتح طلبي") + " ("+count+")"}><i className="aw-bag-icon" aria-hidden/><span>{t("Ma demande","طلبي")}</span><b key={count} className="aw-count">{count}</b></button>
            <button type="button" className="aw-menu-toggle" aria-expanded={menu} aria-label={t("Menu","القائمة")} onClick={()=>setMenu(!menu)}>{menu?"✕":"☰"}</button>
          </div>
        </div>
      </div>

      <div id="accueil" className="aw-hero">
        <picture className="aw-hero-media" aria-hidden="true">
          <source media="(max-width: 760px)" srcSet="/site/hero-mobile.webp"/>
          <img src="/site/hero.webp" alt="" fetchPriority="high" width={1672} height={941}/>
        </picture>
        <div className="aw-hero-glow" aria-hidden="true"/>
        <div className="aw-hero-inner">
          <div className="aw-hero-content">
            <div className="aw-eyebrow aw-eyebrow-light aw-entry aw-entry-1"><span/> {t("Distribution d'eau · Ezzahra","توزيع المياه · الزهراء")}</div>
            <h1 className="aw-entry aw-entry-2">{t("L'eau.","الماء.")}<br/><em>{t("À votre portée.","بين أيديكم.")}</em></h1>
            <p className="aw-entry aw-entry-3">{t("Les marques que vous aimez, en packs. Un partenaire pour vos approvisionnements, à Ezzahra et selon votre zone.", "علامات المياه المفضلة لديكم بالباكات. شريك لتزويد محلاتكم واحتياجاتكم، في الزهراء وحسب منطقتكم.")}</p>
            <div className="aw-hero-actions aw-entry aw-entry-4">
              <a href="#catalogue" className="aw-btn aw-btn-light aw-hero-primary">{t("Découvrir les marques","اكتشف العلامات")} <span aria-hidden>↘</span></a>
              <a href={contact} target="_blank" rel="noopener noreferrer" className="aw-btn aw-btn-glass">{t("WhatsApp","واتساب")} <span aria-hidden>↗</span></a>
            </div>
          </div>
          <a href="#catalogue" className="aw-scroll-hint aw-entry aw-entry-4" aria-label={t("Défiler vers le catalogue","مرر إلى الكتالوج")}><span aria-hidden>↓</span>{t("Explorer le catalogue","استكشف الكتالوج")}</a>
        </div>
      </div>

      <div className="aw-body">
        <section id="catalogue" className="aw-section aw-catalogue">
          <div className="aw-section-heading" data-reveal>
            <div><div className="aw-eyebrow"><span/>{t("Le catalogue","الكتالوج")}</div><h2>{t("L'eau que vous connaissez.","المياه التي تعرفونها.")}</h2><p>{t("Choisissez vos marques et le nombre de packs souhaité. Nous confirmerons les formats, le prix et la disponibilité.", "اختاروا العلامات وعدد الباكات المطلوبة، وسنؤكد الأحجام والأسعار والتوفر.")}</p></div>
            <label className="aw-search"><span aria-hidden>⌕</span><input value={query} onChange={e=>setQuery(e.target.value)} placeholder={t("Rechercher une marque","ابحث عن علامة")} aria-label={t("Rechercher une marque","ابحث عن علامة")} /></label>
          </div>
          <div className="aw-brand-grid">
            {filtered.map(b => (
              <article className="aw-product" data-reveal key={b.id} data-selected={(cart[b.id] ?? 0)>0}>
                <div className="aw-product-art" style={{background:b.color,color:b.ink}}>
                  {b.image ? <img src={b.image} alt={b.name}/> : <div className="aw-brand-type"><b>{b.name}</b><small>{b.ar}</small></div>}
                </div>
                <div className="aw-product-info"><h3>{b.name}</h3><p>{t("Eau conditionnée en packs","مياه معبأة بالباكات")}</p>
                  {(cart[b.id] ?? 0) > 0 ?
                    <div className="aw-quantity" aria-label={t("Quantité de packs","عدد الباكات")}><button type="button" aria-label={t("Retirer un pack","احذف باك")} onClick={()=>change(b.id,-1)}>−</button><strong>{cart[b.id]} {t("pack(s)","باك")}</strong><button type="button" aria-label={t("Ajouter un pack","أضف باك")} onClick={()=>change(b.id,1)}>+</button></div>
                    : <button type="button" className="aw-add" onClick={()=>change(b.id,1)}>{t("Ajouter","أضف")} <span aria-hidden>+</span></button>}
                </div>
              </article>
            ))}
          </div>
          {filtered.length===0 && <p className="aw-empty">{t("Aucune marque ne correspond à votre recherche.","لا توجد علامة مطابقة للبحث.")}</p>}
          <div className="aw-catalogue-foot" data-reveal><span>{t("Tarifs et formats confirmés avant toute commande.","يتم تأكيد السعر والحجم قبل كل طلب.")}</span><button className="aw-btn aw-btn-dark" onClick={()=>setCartOpen(true)}>{t("Voir ma demande","عرض طلبي")} ({count}) <span aria-hidden>→</span></button></div>
        </section>

        <section id="services" className="aw-section aw-service-section">
          <div data-reveal><div className="aw-eyebrow"><span/>{t("Nos services","خدماتنا")}</div><h2>{t("Pour votre activité. Pour votre quotidien.","لتجارتكم. ليومكم.")}</h2></div>
          <div className="aw-service-grid">
            <article className="aw-service aw-service-pro" data-reveal>
              <div className="aw-service-picture"><img src="/site/warehouse.webp" alt="" width={960} height={720} loading="lazy"/><small className="aw-photo-note">{t("Visuel d’illustration","صورة توضيحية")}</small></div>
              <div className="aw-service-content">
              <div className="aw-service-label">{t("Professionnels","للمهنيين")}</div><h3>{t("Votre commerce, notre priorité.","تجارتكم أولويتنا.")}</h3><p>{t("Épiceries, supérettes, cafés, restaurants et entreprises : préparez vos volumes et parlons de vos approvisionnements.", "المحلات والمقاهي والمطاعم والمؤسسات: حضّروا الكميات المطلوبة وتواصلوا معنا بشأن التزويد.")}</p><button type="button" onClick={()=>chooseAudience("pro")}>{t("Préparer une demande pro","حضّر طلباً مهنياً")} <span aria-hidden>↗</span></button>
              </div>
            </article>
            <article className="aw-service aw-service-home" data-reveal>
              <div className="aw-service-picture"><img src="/site/home.webp" alt="" width={960} height={720} loading="lazy"/><small className="aw-photo-note">{t("Visuel d’illustration","صورة توضيحية")}</small></div>
              <div className="aw-service-content">
              <div className="aw-service-label">{t("Particuliers","للأفراد")}</div><h3>{t("L'eau au quotidien.","الماء كل يوم.")}</h3><p>{t("Vous souhaitez des packs pour votre foyer ? Contactez-nous pour connaître les possibilités de commande et de livraison dans votre zone.", "تحتاجون إلى باكات لمنزلكم؟ تواصلوا معنا للتعرف على إمكانيات الطلب والتوصيل إلى منطقتكم.")}</p><button type="button" onClick={()=>chooseAudience("home")}>{t("Préparer une demande","حضّر طلباً")} <span aria-hidden>↗</span></button>
              </div>
            </article>
          </div>
        </section>

        <section className="aw-offer" data-reveal>
          <div><div className="aw-eyebrow aw-eyebrow-light"><span/>{t("Offres commerciales","العروض التجارية")}</div><h2>{t("Parlons de votre prochain réapprovisionnement.","لنتحدث عن طلبكم القادم.")}</h2><p>{t("Contactez-nous pour connaître les offres commerciales du moment et les conditions adaptées à votre demande.", "تواصلوا معنا لمعرفة العروض الحالية والشروط المناسبة لطلبكم.")}</p></div>
          <a href={wa(t("Bonjour AW Distribution, quelles sont vos offres commerciales du moment ?", "مرحبا AW Distribution، ما هي عروضكم التجارية الحالية؟"))} target="_blank" rel="noopener noreferrer" className="aw-btn aw-btn-light">{t("Demander les offres","استفسر عن العروض")} <span aria-hidden>↗</span></a>
        </section>

        <section id="contact" className="aw-section aw-contact" data-reveal>
          <div><div className="aw-eyebrow"><span/>{t("Contact","اتصل بنا")}</div><h2>{t("Restons en contact.","لنبقَ على تواصل.")}</h2><p>{t("Notre activité est basée à Ezzahra, Ben Arous. Contactez-nous pour vérifier la desserte de votre zone.", "نشاطنا في الزهراء، بن عروس. تواصلوا معنا للتأكد من إمكانية التوزيع إلى منطقتكم.")}</p></div>
          <div className="aw-contact-actions"><a href={"tel:+"+phone} className="aw-phone"><small>{t("Téléphone","الهاتف")}</small><strong dir="ltr">{phoneDisplay}</strong></a><a href={contact} target="_blank" rel="noopener noreferrer" className="aw-btn aw-btn-dark">WhatsApp <span aria-hidden>↗</span></a></div>
        </section>
      </div>

      <footer className="aw-footer">
        <div><a href="#accueil" className="aw-wordmark"><img src="/aw-icon.svg" alt="" width={40} height={40}/><span><b>AW</b><strong>DISTRIBUTION</strong></span></a><p>{t("Distribution d'eau · Ezzahra, Ben Arous","توزيع المياه · الزهراء، بن عروس")}</p></div>
        <a href="/connexion">{t("Espace équipe","فضاء الفريق")} ↗</a>
        <small>© {new Date().getFullYear()} AW Distribution</small>
      </footer>

      {count > 0 && <button type="button" className="aw-mobile-cart" onClick={()=>setCartOpen(true)} aria-label={t("Voir ma demande","عرض طلبي")} aria-live="polite">
        <span className="aw-mobile-cart-info"><i className="aw-bag-icon" aria-hidden/><span><strong>{t("Ma demande","طلبي")}</strong><small>{count} {t("pack(s) sélectionné(s)","باك محدد")}</small></span></span>
        <span className="aw-mobile-cart-arrow" aria-hidden>↗</span>
      </button>}
      <dialog ref={dialog} aria-labelledby="aw-cart-title" className="aw-cart" onClose={()=>setCartOpen(false)} onCancel={()=>setCartOpen(false)} onClick={e=>{if(e.target===e.currentTarget)setCartOpen(false);}}>
        <div className="aw-cart-panel">
          <div className="aw-cart-head"><div><div className="aw-eyebrow"><span/>{t("Catalogue","الكتالوج")}</div><h2 id="aw-cart-title">{t("Ma demande","طلبي")}</h2></div><button type="button" className="aw-close" onClick={()=>setCartOpen(false)} aria-label={t("Fermer","إغلاق")}>✕</button></div>
          <p>{t("Les prix et la livraison seront confirmés par AW Distribution. Aucun paiement en ligne.", "يتم تأكيد الأسعار والتوصيل من طرف AW Distribution. لا يوجد دفع إلكتروني.")}</p>
          <div className="aw-audience" aria-label={t("Profil du client","نوع الحريف")}>{(["pro","home"] as const).map(a=><button key={a} type="button" aria-pressed={audience===a} className={audience===a?"selected":""} onClick={()=>setAudience(a)}>{a==="pro" ? t("Professionnel","مهني") : t("Particulier","فرد")}</button>)}</div>
          {chosen.length===0 ? <div className="aw-empty-cart"><h3>{t("Votre demande est vide.","طلبك فارغ.")}</h3><p>{t("Ajoutez des marques depuis le catalogue.","أضف علامات من الكتالوج.")}</p><button className="aw-btn aw-btn-dark" onClick={()=>setCartOpen(false)}>{t("Continuer","متابعة")}</button></div> :
            <><div className="aw-cart-items">{chosen.map(b=><div className="aw-cart-item" key={b.id}><div className="aw-mini" style={{background:b.color,color:b.ink}}>{b.name.slice(0,1)}</div><strong>{b.name}</strong><div className="aw-quantity"><button onClick={()=>change(b.id,-1)} type="button" aria-label={t("Diminuer","إنقاص")+" "+b.name}>−</button><strong>{cart[b.id]}</strong><button onClick={()=>change(b.id,1)} type="button" aria-label={t("Augmenter","زيادة")+" "+b.name}>+</button></div></div>)}</div><div className="aw-cart-total"><span>{t("Total des packs","مجموع الباكات")}</span><strong>{count}</strong></div>
              <label className="aw-field">{t("Votre zone (facultatif)","منطقتك (اختياري)")}<input value={area} onChange={e=>setArea(e.target.value)} maxLength={100} placeholder={t("Ex. Ezzahra","مثال: الزهراء")}/></label>
              <label className="aw-field">{t("Formats et précisions (facultatif)","الأحجام والتفاصيل (اختياري)")}<textarea value={details} onChange={e=>setDetails(e.target.value)} maxLength={500} rows={3} placeholder={t("Indiquez les formats souhaités…","اذكر الأحجام المطلوبة…")}/></label>
              <a className="aw-btn aw-btn-whatsapp" href={wa(quoteMessage)} target="_blank" rel="noopener noreferrer">{t("Envoyer via WhatsApp","أرسل عبر واتساب")} ↗</a>
            </>}
        </div>
      </dialog>
    </div>
  );
}
