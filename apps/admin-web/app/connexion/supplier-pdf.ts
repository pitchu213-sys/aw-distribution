import {pdfWithJpegs} from "@aw/shared/invoice-pdf";
import {formatMoney} from "@aw/shared";
import type {SupplierInvoice} from "./supplier-common";
const money=(n:number)=>formatMoney(n);
export function tablePdf(title:string,sub:string,cols:{label:string;width:number;align?:CanvasTextAlign}[],rows:string[][],summary:[string,string][],signature:boolean){
 const W=1240,H=1754,c=document.createElement("canvas");c.width=W;c.height=H;const x=c.getContext("2d");if(!x)throw Error("PDF");
 const ctx=x,imgs:Uint8Array[]=[];let index=0,y=0;
 function write(v:string,xx:number,yy:number,size=25,bold=false,align:CanvasTextAlign="left",color="#123a4b"){ctx.font=(bold?"bold ":"")+size+"px Arial";ctx.fillStyle=color;ctx.textAlign=align;ctx.fillText(v,xx,yy)}
 function wrap(v:string,w:number){const r:string[]=[];let l="";ctx.font="24px Arial";for(const ch of v){if(ctx.measureText(l+ch).width>w&&l){r.push(l);l=""}l+=ch}r.push(l);return r}
 function capture(){imgs.push(Uint8Array.from(atob(c.toDataURL("image/jpeg",.93).split(",")[1]),ch=>ch.charCodeAt(0)))}
 function head(){index++;ctx.fillStyle="white";ctx.fillRect(0,0,W,H);write("AW DISTRIBUTION",65,93,43,true);write(title,1175,96,41,true,"right");ctx.fillStyle="#087f8c";ctx.fillRect(65,116,1110,4);write("Vente en gros d’eaux · Document interne de test",65,156,24,false,"left","#52727b");let yy=208;for(const l of wrap(sub,1090)){write(l,65,yy,24);yy+=32}ctx.fillStyle="#edf5f7";ctx.fillRect(65,yy+10,1110,50);let xx=65;for(const col of cols){write(col.label,xx+(col.align==="right"?col.width-12:12),yy+43,20,true,col.align??"left");xx+=col.width}y=yy+60;write("AW DISTRIBUTION · Document non fiscal",65,H-57,20,false,"left","#52727b");write(String(index),1175,H-57,20,false,"right")}
 head();
 for(const row of rows){const lines=row.map((a,i)=>wrap(a,cols[i].width-24));const rh=Math.max(54,Math.max(...lines.map(a=>a.length))*30+15);if(y+rh>H-160){capture();head()}let xx=65;lines.forEach((a,i)=>{const col=cols[i];a.forEach((line,j)=>write(line,xx+(col.align==="right"?col.width-12:12),y+34+j*30,24,false,col.align??"left"));xx+=col.width});y+=rh;ctx.fillStyle="#dce8eb";ctx.fillRect(65,y,1110,2)}
 if(y+summary.length*47+(signature?180:60)>H-120){capture();head()}
 y+=25;for(const [a,b] of summary){write(a,690,y+=45,25,true,"right");write(b,1175,y,25,true,"right")}
 if(signature){write("Responsable réception · Cachet et signature",1175,y+125,22,false,"right")}
 capture();return new Blob([pdfWithJpegs(imgs,W,H) as BlobPart],{type:"application/pdf"});
}
export function receiptPdf(i:SupplierInvoice,prices:boolean){
 const cols=prices?[{label:"Qté packs",width:145},{label:"Désignation",width:465},{label:"Lot",width:135},{label:"P.U. pack (DT)",width:175,align:"right" as const},{label:"Montant (DT)",width:190,align:"right" as const}]:[{label:"Qté packs",width:170},{label:"Désignation",width:700},{label:"Lot",width:240}];
 const summary:[string,string][]=[["Quantité totale",(i.lines??[]).reduce((a,l)=>a+l.packs,0)+" packs"]];
 if(prices)summary.push(["Total marchandises",money(i.gross_millimes)],["Remise",money(i.discount_millimes)],["TVA",money(i.vat_millimes)],["Timbre",money(i.stamp_millimes)],["Net à payer",money(i.total_millimes)]);
 return tablePdf("Bon de réception","BR-"+i.id.toUpperCase()+" · "+i.received_on+" · Fournisseur : "+i.supplier_name+" · Facture : "+i.reference+" · Dépôt central · Réceptionnaire : "+(i.received_by??"—"),cols,(i.lines??[]).map(l=>[String(l.packs),l.product_brand+" · "+l.product_name+(l.size_ml?" · "+l.size_ml+" ml":""),l.lot_number?"LOT-"+l.lot_number:"—",...(prices?[money(l.unit_cost_millimes*(l.cost_basis==="bottle"?l.bottles_per_pack:1)),money(l.amount_millimes)]:[])]),summary,true);
}
export function statementPdf(title:string,invoices:SupplierInvoice[],period:string){
 const rows=invoices.flatMap(i=>[[i.invoice_date,i.reference+" · "+i.supplier_name,i.regularized?money(i.total_millimes):"À régulariser",i.regularized?money(i.paid_millimes):"—",i.regularized?money(i.total_millimes-i.paid_millimes):"—"],...i.payments.map(p=>[p.payment_date,"↳ "+p.method+" · "+(p.reversed?"annulé":p.status)+(p.reference?" · "+p.reference:""),"",money(p.amount_millimes),""])]);const known=invoices.filter(i=>i.regularized);const sum=(fn:(i:SupplierInvoice)=>number)=>known.reduce((s,i)=>s+fn(i),0);
 return tablePdf("Relevé fournisseur",title+" · Factures : "+period+" · Paiements cumulés à ce jour",[{label:"Date",width:160},{label:"Référence / opération",width:395},{label:"Facture",width:185,align:"right"},{label:"Paiement",width:185,align:"right"},{label:"Solde",width:185,align:"right"}],rows,[["Total factures régularisées",money(sum(i=>i.total_millimes))],["Paiements confirmés",money(sum(i=>i.paid_millimes))],["Chèques en attente",money(sum(i=>i.pending_millimes))],["Reste dû",money(sum(i=>i.total_millimes-i.paid_millimes))],["À régulariser",String(invoices.length-known.length)]],false);
}
export function savePdf(blob:Blob,filename:string,print=false){const u=URL.createObjectURL(blob);if(print){const w=window.open(u,"_blank");if(!w){URL.revokeObjectURL(u);throw Error("Autorisez l’ouverture du PDF ou téléchargez-le.")}}else{const a=document.createElement("a");a.href=u;a.download=filename+".pdf";document.body.append(a);a.click();a.remove()}setTimeout(()=>URL.revokeObjectURL(u),120000)}
