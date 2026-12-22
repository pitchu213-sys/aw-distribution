"use client";
import {formatMoney} from "@aw/shared";
import {pdfWithJpegs} from "@aw/shared/invoice-pdf";
export type InvoiceLine={designation:string;packs:number;unit_millimes:number};
export type Invoice={id?:string;number?:number;status?:string;corrected?:boolean;created_at:string;customer:{name:string;address?:string;phone?:string;fiscal_id?:string};location_name:string;lines:InvoiceLine[];total_millimes:number;paid_millimes:number};
const money=(v:number)=>formatMoney(v).replace(" DT","");
const reference=(v:Invoice)=>v.number?"V-"+String(v.number).padStart(6,"0"):"À confirmer";
const day=(v:Invoice)=>new Date(v.created_at).toLocaleDateString("fr-TN",{timeZone:"Africa/Tunis"});
const testLabel=(v:Invoice)=>v.status==="cancelled"?"ANNULÉE · DOCUMENT DE TEST":v.corrected?"ORIGINAL CORRIGÉ · DOCUMENT DE TEST":"DOCUMENT DE TEST · NON FISCAL";
export function InvoicePreview({invoice:v}:{invoice:Invoice}){
 return <article className="aw-print-invoice" lang="fr" dir="ltr">
  <div className="aw-invoice-head"><div><strong className="aw-invoice-brand">AW<span> DISTRIBUTION</span></strong><p>Vente en gros d’eaux</p></div><div className="aw-ref"><h2>Facture</h2><b>{reference(v)}</b><small>{day(v)}</small></div></div>
  <div className="aw-invoice-test">{testLabel(v)}</div>
  <div className="aw-invoice-client"><small>CLIENT</small><strong>{v.customer.name}</strong>{v.customer.address&&<span>{v.customer.address}</span>}{v.customer.phone&&<span>{v.customer.phone}</span>}{v.customer.fiscal_id&&<span>MF : {v.customer.fiscal_id}</span>}<small>{v.location_name}</small></div>
  <table className="aw-invoice-table"><thead><tr><th>Qté</th><th>Désignation</th><th>Prix unitaire</th><th>Montant</th></tr></thead><tbody>{v.lines.map((l,i)=><tr key={i}><td>{l.packs}</td><td>{l.designation}</td><td>{money(l.unit_millimes)}</td><td>{money(l.packs*l.unit_millimes)}</td></tr>)}</tbody></table>
  <div className="aw-invoice-total"><div><span>Total</span><strong>{formatMoney(v.total_millimes)}</strong></div><div><span>Payé à la vente</span><b>{formatMoney(v.paid_millimes)}</b></div><div><span>Reste initial</span><b>{formatMoney(v.total_millimes-v.paid_millimes)}</b></div></div>
  <div className="aw-invoice-sign">Cachet et signature</div><footer>AW DISTRIBUTION · Référence interne de développement</footer>
 </article>
}
// A4 PDF: each page is a high-resolution raster of the original invoice. This
// renders customer names in French or Arabic using the device's actual fonts,
// without sending commercial information to any outside service.
function wrap(ctx:CanvasRenderingContext2D,s:string,max:number){const result:string[]=[];let line="";for(const word of s.split(/\s+/)){for(const ch of word+" "){if(ctx.measureText(line+ch).width>max&&line){result.push(line.trim());line=""}line+=ch}}if(line.trim())result.push(line.trim());return result.length?result:[""]}
export async function makeInvoicePdf(v:Invoice){
 await document.fonts.ready;
 const W=1240,H=1754,canvas=document.createElement("canvas");canvas.width=W;canvas.height=H;const ctx=canvas.getContext("2d");if(!ctx)throw Error("PDF");
 const jpgs:Uint8Array[]=[];
 const navy="#073b50",teal="#087f8c",muted="#4c6670";
 function write(str:string,x:number,y:number,font="25px Arial",color=navy,align:CanvasTextAlign="left"){ctx!.font=font;ctx!.fillStyle=color;ctx!.textAlign=align;ctx!.fillText(str,x,y)}
 const pageHeader=(index:number)=>{ctx.fillStyle="#fff";ctx.fillRect(0,0,W,H);write("AW",80,122,"bold 64px Arial");write("DISTRIBUTION",185,122,"bold 38px Arial");write("Vente en gros d’eaux",80,168,"27px Arial",muted);write("Facture",1160,119,"bold 54px Arial",navy,"right");write(reference(v)+" · "+day(v),1160,167,"25px Arial",muted,"right");ctx.fillStyle=teal;ctx.fillRect(80,196,1080,4);write(testLabel(v),80,238,"bold 23px Arial","#a64a2e");write("CLIENT",80,294,"bold 22px Arial",muted);let y=332;ctx.font="bold 30px Arial";for(const l of wrap(ctx,v.customer.name,1040)){write(l,80,y,"bold 30px Arial");y+=38}for(const item of [v.customer.address,v.customer.phone,v.customer.fiscal_id?"MF : "+v.customer.fiscal_id:"",v.location_name].filter(Boolean)){ctx.font="24px Arial";for(const l of wrap(ctx,item!,1040)){write(l,80,y,"24px Arial",muted);y+=30}}ctx.fillStyle="#edf5f7";ctx.fillRect(80,y+20,1080,56);write("Qté",105,y+57,"bold 25px Arial");write("Désignation",220,y+57,"bold 25px Arial");write("P. unitaire",950,y+57,"bold 25px Arial",navy,"right");write("Montant",1135,y+57,"bold 25px Arial",navy,"right");write("AW DISTRIBUTION · Référence interne de développement",80,H-70,"20px Arial",muted);write(String(index),1160,H-70,"20px Arial",muted,"right");return y+76};
 const capture=()=>{const raw=atob(canvas.toDataURL("image/jpeg",.94).split(",")[1]);jpgs.push(Uint8Array.from(raw,ch=>ch.charCodeAt(0)))};
 let page=1,y=pageHeader(page);
 for(const l of v.lines){ctx.font="26px Arial";const lines=wrap(ctx,l.designation,485),rowH=Math.max(58,lines.length*34+24);if(y+rowH>H-350){capture();y=pageHeader(++page)}write(String(l.packs),105,y+37);lines.forEach((s,j)=>write(s,220,y+37+34*j,"26px Arial"));write(money(l.unit_millimes),950,y+37,"26px Arial",navy,"right");write(money(l.unit_millimes*l.packs),1135,y+37,"26px Arial",navy,"right");y+=rowH;ctx.fillStyle="#d5e2e6";ctx.fillRect(80,y,1080,2)}
 if(y>H-370){capture();y=pageHeader(++page)}
 y+=30;ctx.fillStyle="#edf5f7";ctx.fillRect(660,y,500,178);write("Total",686,y+44,"bold 28px Arial");write(formatMoney(v.total_millimes),1135,y+44,"bold 29px Arial",navy,"right");write("Payé à la vente",686,y+93);write(formatMoney(v.paid_millimes),1135,y+93,"25px Arial",navy,"right");write("Reste initial",686,y+141);write(formatMoney(v.total_millimes-v.paid_millimes),1135,y+141,"25px Arial",navy,"right");write("Cachet et signature",1135,y+246,"22px Arial",muted,"right");capture();
 return new Blob([pdfWithJpegs(jpgs,W,H) as BlobPart],{type:"application/pdf"})
}
export async function downloadInvoice(v:Invoice){const blob=await makeInvoicePdf(v);const url=URL.createObjectURL(blob);const a=document.createElement("a");a.href=url;a.download="AW-"+reference(v)+".pdf";document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),60000)}
