import {test} from "node:test";
import assert from "node:assert/strict";
import {pdfWithJpegs} from "./invoice-pdf.ts";
test("invoice PDF uses A4, independent page images and byte-accurate xref offsets",()=>{
 const jpg=Uint8Array.from([255,216,255,224,0,4,0,255,217]);
 const output=pdfWithJpegs([jpg,jpg],1240,1754);
 const b=Buffer.from(output),text=b.toString("latin1");
 assert(text.startsWith("%PDF-1.4"));
 assert(text.includes("/Count 2 /Kids [3 0 R 6 0 R]"));
 assert.equal((text.match(/\/MediaBox \[0 0 595\.28 841\.89\]/g)||[]).length,2);
 const pos=Number(text.match(/startxref\n(\d+)/)![1]);
 assert.equal(text.slice(pos,pos+4),"xref");
 const rows=text.slice(pos).split("\n").slice(3,11);
 rows.forEach((r,i)=>{const offset=Number(r.slice(0,10));assert.equal(text.slice(offset,offset+7),String(i+1)+" 0 obj")});
});
