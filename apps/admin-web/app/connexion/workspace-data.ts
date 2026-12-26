import type { GlobalData } from "./global-types";
import type { SupplierInvoice } from "./supplier-common";

export type Lang="fr"|"ar";
export type Label=readonly [string,string];
export type Section="home"|"sales"|"purchases"|"stock"|"clients"|"fleet"|"finances"|"reports"|"settings"|"notifications"|"website";
export type Screen="sale"|"history"|"receipts"|"purchaseNew"|"purchaseHistory"|"suppliers"|"supplierAccounts"|"products"|"stock"|"stockJournal"|"counts"|"lots"|"customers"|"debtors"|"vehicle"|"handover"|"expenses"|"cashJournal"|"capital"|"access"|"financialReport"|"notificationSettings"|"webCatalogue"|"webOffers"|"webSettings";
export type Destination={section:Section;screen?:Screen;id?:string};
export type Action={screen:Screen;label:Label;description:Label;icon:string};
export type Module={section:Section;label:Label;description:Label;icon:string;actions:Action[]};
const action=(screen:Screen,icon:string,fr:string,ar:string,desc:string,descAr:string):Action=>({screen,icon,label:[fr,ar],description:[desc,descAr]});
export const modules:Module[]=[
 {section:"sales",label:["Ventes","المبيعات"],description:["Vendre, consulter les factures","البيع والفواتير"],icon:"cart",actions:[action("sale","cart","Vente passage","بيع المستودع","Nouvelle vente depuis le dépôt","بيع جديد من المستودع"),action("history","receipt","Factures & retours","الفواتير والمرتجعات","Historique de toutes les ventes, corrections et retours","سجل المبيعات والتصحيحات والمرتجعات")]},
 {section:"purchases",label:["Achats","المشتريات"],description:["Réceptions et règlements fournisseurs","الاستلام وخلاص الموردين"],icon:"load",actions:[action("purchaseNew","camera","Nouvelle réception / Scan","استلام جديد / مسح","Saisir ou scanner une facture fournisseur","إدخال أو مسح فاتورة مورد"),action("purchaseHistory","receipt","Factures & bons de réception","الفواتير ووصولات الاستلام","Brouillons, réceptions validées, documents PDF","المسودات والاستلامات والوثائق"),action("suppliers","store","Fournisseurs","الموردون","Répertoire des fournisseurs","دليل الموردين"),action("supplierAccounts","wallet","Comptes fournisseurs","حسابات الموردين","Dettes, règlements et chèques fournisseurs","ديون الموردين والخلاص والشيكات")]},
 {section:"stock",label:["Stock","المخزون"],description:["Produits, lots et mouvements","المنتجات والدفعات والحركات"],icon:"package",actions:[action("stock","package","Stock par emplacement","المخزون حسب الموقع","Dépôt, camions et chargements","المستودع والشاحنات والتحميل"),action("products","store","Produits & tarifs","المنتجات والأسعار","Fiches, photos et trois offres","البطاقات والصور والعروض الثلاثة"),action("lots","layers","Lots d’achat","دفعات الشراء","Quantités et coûts d’origine","الكميات وتكلفة الشراء الأصلية"),action("stockJournal","receipt","Mouvements & transferts","الحركات والتحويلات","Historique et transferts à réceptionner","السجل والتحويلات المطلوب استلامها"),action("counts","check","Inventaires","الجرد","Comptages et écarts à vérifier","الجرد والفوارق للمراجعة")]},
 {section:"clients",label:["Clients","الحرفاء"],description:["Fiches, dettes et encaissements","البطاقات والمتخلدات والتحصيل"],icon:"users",actions:[action("customers","users","Répertoire clients","دليل الحرفاء","Créer, rechercher et consulter les fiches","إضافة وبحث وعرض البطاقات"),action("debtors","wallet","Créances & encaissements","المتخلدات والتحصيل","Clients débiteurs et règlement des impayés","الحرفاء المدينون وخلاص المتخلدات"),action("receipts","receipt","Journal des encaissements","سجل التحصيل","Paiements, recouvrements et remboursements","الخلاص والتحصيل والاسترجاع")]},
 {section:"fleet",label:["Flotte","الشاحنات"],description:["Véhicules, dépenses et remises","الشاحنات والمصاريف والتسليم"],icon:"truck",actions:[action("vehicle","truck","Véhicules & documents","الشاحنات والوثائق","Échéances, frais des camions et contrôle des dépenses","الآجال ومصاريف الشاحنات والموافقة"),action("handover","cash","Clôtures & remises de caisse","الإغلاقات وتسليم الصندوق","Solde par camion et réception des espèces","رصيد كل شاحنة واستلام الأموال")]},
 {section:"finances",label:["Finances","المالية"],description:["Caisse globale et charges","الصندوق الموحد والمصاريف"],icon:"wallet",actions:[action("cashJournal","cash","Journal de caisse","سجل الصندوق","Mouvements hors ventes et solde central","الحركات خارج البيع والرصيد المركزي"),action("expenses","receipt","Dépenses & échéances","المصاريف والآجال","Charges, paiements, rémunérations et récurrences","المصاريف والخلاص والمستحقات والتكرار")]},
 {section:"website",label:["Site web","الموقع الإلكتروني"],description:["Catalogue public, offres et contenu","الكتالوج العمومي والعروض والمحتوى"],icon:"store",actions:[action("webCatalogue","package","Catalogue en ligne","الكتالوج الإلكتروني","Publier les produits et leurs photos","نشر المنتجات وصورها"),action("webOffers","receipt","Offres publiques","العروض العمومية","Créer et programmer les promotions","إنشاء العروض وبرمجتها"),action("webSettings","settings","Contenu & contact","المحتوى والاتصال","Textes, zones, téléphone et activation","النصوص والمناطق والهاتف والتفعيل")]},
 {section:"reports",label:["Rapports","التقارير"],description:["Analyses, comparatifs et exports","التحاليل والمقارنات والتصدير"],icon:"chart",actions:[action("financialReport","chart","Rapport financier","التقرير المالي","Périodes, camions, marge et exports PDF/Excel","الفترات والشاحنات والربح وتصدير PDF وExcel")]},
 {section:"settings",label:["Paramètres","الإعدادات"],description:["Capital, catégories et accès","رأس المال والأصناف والصلاحيات"],icon:"settings",actions:[action("capital","shield","Capital & catégories","رأس المال والأصناف","Apports, prélèvements, catégories et journal des corrections","إضافات وسحوبات وأصناف وسجل التصحيحات"),action("access","user","Compte & accès","الحساب والصلاحيات","Identité, camions et emplacements autorisés","الهوية والشاحنات ومواقع التخزين"),action("notificationSettings","bell","Notifications push","التنبيهات الفورية","Activer les alertes sur cet appareil","تفعيل التنبيهات على هذا الجهاز")]}
];
export type StockOverview={locations:{id:string;name:string;kind:string}[];products:{id:string;name:string;brand:string;active:boolean}[];balances:{location_id:string;product_id:string;packs:number}[];documents:{id:string;kind:string;status:string;source_id:string|null;destination_id:string|null;created_at:string}[];counts:{id:string;location_id:string;status:string;created_at:string}[]};
export type FleetOverview={locations:{id:string;name:string;kind:string;metrics:{available_millimes:number;packs:number;sales_millimes:number}}[];expenses:{id:string;location_id:string;category:string;status:string;amount_millimes:number;expense_date:string}[];documents:{id:string;location_id:string;category:string;expires_on:string;days_left:number}[];closures:{id:string;location_id:string;day:string;reviewed_at:string|null;expected_millimes:number}[]};
export type CustomerOverview={customers:{id:string;name:string;debt_millimes:number}[];sales:{id:string;status:string;created_at:string;customer_name:string;location_name:string;net_millimes:number}[]};
export type SupplierOverview={invoices:SupplierInvoice[];suppliers:{id:string;name:string}[]};
export type Snapshot={global:GlobalData|null;stock:StockOverview|null;fleet:FleetOverview|null;customers:CustomerOverview|null;supplier:SupplierOverview|null};
export const emptySnapshot:Snapshot={global:null,stock:null,fleet:null,customers:null,supplier:null};
export const localDay=(time=new Date())=>new Intl.DateTimeFormat("sv-SE",{timeZone:"Africa/Tunis",year:"numeric",month:"2-digit",day:"2-digit"}).format(time);
export function dayDistance(day:string,now:string){return Math.round((Date.parse(day+"T00:00:00Z")-Date.parse(now+"T00:00:00Z"))/86400000)}
export function dashboardNumbers(g:GlobalData|null){
 const d=g?.series.find(d=>d.day===g.today);
 return {liquid:g?g.available_millimes+g.truck_cash_millimes:null,stock:g?.stock_millimes??null,total:g?g.available_millimes+g.truck_cash_millimes+g.stock_millimes:null,central:g?.available_millimes??null,truck:g?.truck_cash_millimes??null,sales:d?.sales??null,margin:d?.margin??null,expenses:d?.expenses??null,loss:d?.loss??null,net:d?d.margin-d.expenses-d.loss:null,debt:g?.customer_debt_millimes??null};
}
export type Notice={id:string;priority:"urgent"|"action"|"info";title:Label;detail:string;date:string;target:Destination};
export function notices(s:Snapshot,day:string):Notice[]{
 const out:Notice[]=[];const push=(id:string,priority:Notice["priority"],title:Label,detail:string,date:string,target:Destination)=>out.push({id,priority,title,detail,date,target});
 const due=(id:string,title:Label,detail:string,date:string|null,target:Destination)=>{if(!date)return;const distance=dayDistance(date,day);if(distance<=30)push(id,distance<0?"urgent":"action",title,detail,date,target)};
 const loc=(id:string|null)=>s.fleet?.locations.find(l=>l.id===id)?.name??s.stock?.locations.find(l=>l.id===id)?.name??"";
 for(const i of s.supplier?.invoices??[]){
  const target:Destination={section:"purchases",screen:"supplierAccounts",id:i.id};
  if(i.regularized&&i.total_millimes>i.paid_millimes){
   // A reserved cheque is tracked separately. Do not show the same amount as an additional payment to make.
   if(i.total_millimes>i.paid_millimes+i.pending_millimes)due("supplier:"+i.id,["Facture fournisseur à régler","فاتورة مورد للخلاص"],i.supplier_name+" · "+i.reference,i.due_date,target);
   for(const p of i.payments.filter(p=>p.status==="pending"&&!p.reversed))due("supplier-cheque:"+p.id,["Chèque fournisseur à suivre","متابعة شيك مورد"],i.supplier_name+" · "+p.reference,p.cheque_due,target);
  }
  if(dayDistance(i.received_on,day)>=-7&&i.received_on<=day)push("receipt:"+i.id,"info",["Réception enregistrée","استلام مسجل"],i.supplier_name+" · "+i.reference,i.received_on,{section:"purchases",screen:"purchaseHistory",id:i.id});
 }
 for(const e of s.global?.expenses??[]){
  if(e.cancelled_at||e.paid_millimes>=e.amount_millimes)continue;
  const target:Destination={section:"finances",screen:"expenses"};
  if(e.amount_millimes>e.paid_millimes+e.pending_millimes)due("expense:"+e.id,["Dépense à régler","مصروف للخلاص"],e.category_name,e.due_date,target);
  for(const p of e.payments.filter(p=>p.status==="pending"&&!p.reversed))due("expense-cheque:"+p.id,["Chèque de dépense à suivre","متابعة شيك مصروف"],e.category_name+" · "+p.reference,p.cheque_due,target);
 }
 for(const v of s.fleet?.documents??[])due("vehicle-doc:"+v.id,[v.category==="insurance"?"Assurance véhicule":v.category==="vignette"?"Vignette":"Visite technique",v.category==="insurance"?"تأمين الشاحنة":v.category==="vignette"?"معلوم الجولان":"الفحص الفني"],loc(v.location_id),v.expires_on,{section:"fleet",screen:"vehicle",id:v.location_id});
 for(const e of s.fleet?.expenses??[])if(e.status==="pending")push("vehicle-expense:"+e.id,"action",["Dépense véhicule à contrôler","مصروف شاحنة للمراجعة"],loc(e.location_id)+" · "+e.category,e.expense_date,{section:"fleet",screen:"vehicle",id:e.location_id});
 for(const c of s.fleet?.closures??[])if(!c.reviewed_at)push("handover:"+c.id,"action",["Remise de caisse à confirmer","تسليم صندوق للتأكيد"],loc(c.location_id),c.day,{section:"fleet",screen:"handover",id:c.location_id});
 for(const d of s.stock?.documents??[])if(d.status==="pending")push("stock:"+d.id,"action",["Transfert à réceptionner","تحويل للاستلام"],[loc(d.source_id),loc(d.destination_id)].filter(Boolean).join(" → "),d.created_at.slice(0,10),{section:"stock",screen:"stockJournal"});
 for(const c of s.stock?.counts??[])if(c.status==="submitted")push("count:"+c.id,"action",["Inventaire à vérifier","جرد للمراجعة"],loc(c.location_id),c.created_at.slice(0,10),{section:"stock",screen:"counts"});
 if(s.stock){const quantities=new Map<string,number>();for(const b of s.stock.balances)quantities.set(b.product_id,(quantities.get(b.product_id)??0)+b.packs);for(const p of s.stock.products.filter(p=>p.active&&(quantities.get(p.id)??0)===0))push("stock-empty:"+p.id,"info",["Produit en rupture de stock","منتج نفد من المخزون"],p.brand+" · "+p.name,day,{section:"stock",screen:"stock"});}
 return out.sort((a,b)=>({urgent:0,action:1,info:2}[a.priority]-{urgent:0,action:1,info:2}[b.priority])||(a.priority==="info"?b.date.localeCompare(a.date):a.date.localeCompare(b.date))||a.id.localeCompare(b.id));
}
export const noticeVersion=(n:Notice)=>n.id+"|"+n.priority+"|"+(n.id.startsWith("stock-empty:")?"":n.date);
