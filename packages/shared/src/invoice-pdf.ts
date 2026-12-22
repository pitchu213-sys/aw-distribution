const bytes=(s:string)=>new TextEncoder().encode(s);
export function pdfWithJpegs(jpegs:Uint8Array[],width:number,height:number):Uint8Array{
 const parts:Uint8Array[]=[];const offsets:number[]=[0];let length=0;
 const add=(v:string|Uint8Array)=>{const b=typeof v==="string"?bytes(v):v;parts.push(b);length+=b.length};
 const obj=(n:number,body:()=>void)=>{offsets[n]=length;add(n+" 0 obj\n");body();add("\nendobj\n")};
 add("%PDF-1.4\n%AW\n");
 const ids=jpegs.map((_,i)=>3+i*3);
 obj(1,()=>add("<< /Type /Catalog /Pages 2 0 R >>"));
 obj(2,()=>add("<< /Type /Pages /Count "+jpegs.length+" /Kids ["+ids.map(n=>n+" 0 R").join(" ")+"] >>"));
 jpegs.forEach((jpg,i)=>{const n=ids[i];const stream="q\n595.28 0 0 841.89 0 0 cm\n/Im0 Do\nQ\n";obj(n,()=>add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595.28 841.89] /Resources << /XObject << /Im0 "+(n+1)+" 0 R >> >> /Contents "+(n+2)+" 0 R >>"));obj(n+1,()=>{add("<< /Type /XObject /Subtype /Image /Width "+width+" /Height "+height+" /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length "+jpg.length+" >>\nstream\n");add(jpg);add("\nendstream")});obj(n+2,()=>{add("<< /Length "+bytes(stream).length+" >>\nstream\n");add(stream);add("endstream")})});
 const xref=length;add("xref\n0 "+offsets.length+"\n0000000000 65535 f \n");for(let i=1;i<offsets.length;i++)add(String(offsets[i]).padStart(10,"0")+" 00000 n \n");add("trailer\n<< /Size "+offsets.length+" /Root 1 0 R >>\nstartxref\n"+xref+"\n%%EOF\n");
 const result=new Uint8Array(length);let pos=0;for(const p of parts){result.set(p,pos);pos+=p.length}return result
}
