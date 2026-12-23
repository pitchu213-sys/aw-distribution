import {reportXlsx,type Sheet} from "@aw/shared/report-xlsx";
import {tablePdf,savePdf} from "./supplier-pdf";
import {money} from "./supplier-common";
import {type GlobalData,result,vehicleNames} from "./global-types";
export function financeReport(d:GlobalData,locationId:string,format:"pdf"|"xlsx"){
 const loc=d.locations.find(l=>l.id===locationId);const m=loc??d;
 const title=loc?.name??"Entreprise";
 const summary:[string,number][]=[["Ventes nettes",m.sales_millimes],["Marge commerciale FIFO",m.margin_millimes],["Charges engagées",m.expenses_millimes],["Charges réglées (factures de période)",m.expenses_paid_millimes],["Pertes stock",m.loss_millimes],["Résultat de gestion indicatif",result(m)],["Stock actuel",m.stock_millimes]];
 if(loc)summary.push(["Caisse comptable du site",loc.cash_millimes]);
 else summary.push(["Caisse globale comptable",d.book_millimes],["Chèques réservés",d.reserved_millimes],["Liquidité disponible",d.available_millimes],["Caisse des camions",d.truck_cash_millimes],["Remises en attente",d.pending_handover_millimes],["Créances clients",d.customer_debt_millimes],["Dettes fournisseurs connues",d.supplier_debt_millimes],["Capital initial",d.initial_millimes??0],["Apports",d.additional_millimes],["Prélèvements personnels",d.withdrawn_millimes]);
 const period=(date:string)=>date>=d.from&&date<=d.to;
 const ex=d.expenses.filter(e=>period(e.expense_date)&&(!loc||e.location_id===loc.id));
 const ve=d.vehicle_expenses.filter(e=>period(e.expense_date)&&(!loc||e.location_id===loc.id));
 const expenseRows=[...ex.map(e=>[e.expense_date,e.category_name,e.location_name??"Entreprise",e.driver_name??"",e.amount_millimes/1000,e.paid_millimes/1000,e.pending_millimes/1000,e.cancelled_at?"Annulée":e.amount_millimes===e.paid_millimes?"Payée":"À payer",e.note]),...ve.map(e=>[e.expense_date,vehicleNames[e.category]??e.category,e.location_name,e.driver_name,e.amount_millimes/1000,e.posted?e.amount_millimes/1000:0,0,e.reversed?"Annulée":e.posted?"Payée":e.status,e.note])];
 const stub="AW-Rapport-"+d.from+"-"+d.to+(loc?"-"+loc.name.replace(/[^\w-]/g,"-"):"");
 if(format==="pdf"){
 const rows=expenseRows.map(r=>[String(r[0]),[r[1],r[2],r[3],r[7]].filter(Boolean).join(" · "),money(Math.round(Number(r[4])*1000)),money(Math.round(Number(r[5])*1000))]);
 savePdf(tablePdf("Rapport de gestion",title+" · "+d.from+" — "+d.to+" · Situation actualisée au "+d.today+" · Résultat indicatif non fiscal",[ {label:"Date",width:160},{label:"Dépense / état",width:550},{label:"Montant DT",width:200,align:"right"},{label:"Payé DT",width:200,align:"right"}],rows,summary.map(([a,b])=>[a,money(b)]),false),stub);return
 }
 const sheets:Sheet[]=[{name:"Synthèse",rows:[["Indicateur","Valeur (DT)"],["Périmètre",title],["Période",d.from+" — "+d.to],["Situation au",d.today],...summary.map(([a,b])=>[a,b/1000]),["Note","Résultat de gestion indicatif; pas un bilan fiscal."],["Factures fournisseur à régulariser",d.unknown_invoices]]},{name:"Dépenses",rows:[["Date","Catégorie","Site","Chauffeur","Montant DT","Payé DT","Réservé DT","État","Note"],...expenseRows]}];
 if(!loc)sheets.push({name:"Comparatif",rows:[["Site","Ventes DT","Marge DT","Charges DT","Pertes DT","Résultat DT"],...d.locations.map(l=>[l.name,l.sales_millimes/1000,l.margin_millimes/1000,l.expenses_millimes/1000,l.loss_millimes/1000,result(l)/1000])]},{name:"Évolution",rows:[["Date","Ventes DT","Marge DT","Charges DT","Pertes DT","Caisse globale DT"],...d.series.map(s=>[s.day,s.sales/1000,s.margin/1000,s.expenses/1000,s.loss/1000,s.book/1000])]},{name:"Capital",rows:[["Date","Nature","Montant DT","État","Motif","Responsable"],...d.capital.filter(c=>period(c.created_at.slice(0,10))).map(c=>[c.created_at.slice(0,10),c.kind,c.amount_millimes/1000,c.cancelled_at?"Annulé":"Confirmé",c.note,c.actor])]},{name:"Journal caisse",rows:[["Date","Nature","Site","Montant DT","Motif"],...d.movements.map(m=>[m.created_at.slice(0,10),m.kind,d.locations.find(l=>l.id===m.location_id)?.name??m.location_id,m.amount_millimes/1000,m.note])]}, {name:"Annulations",rows:[["Date","Nature","Référence","Motif","Responsable"],...d.reversals.filter(r=>period(r.created_at.slice(0,10))).map(r=>[r.created_at.slice(0,10),r.target_kind,r.target_id,r.note,r.actor])]});
 const b=new Blob([reportXlsx(sheets) as BlobPart],{type:"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"});const u=URL.createObjectURL(b),a=document.createElement("a");a.href=u;a.download=stub+".xlsx";document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(u),60000)
}
