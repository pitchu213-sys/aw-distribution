import test from "node:test";
import assert from "node:assert/strict";
import {readPublicWebsite,safePhoto,formatVolume} from "../app/site/website-data.ts";
function fakeDb(live,fail=""){
 const calls=[];
 const data={website_settings:{id:1,catalogue_live:live},website_products:[{id:"public-product",name:"Pack",brand:"QA",size_ml:1500,bottles_per_pack:6}],website_offers:[]};
 return {calls,client:{from(table){
   calls.push({table});const call=calls.at(-1);
   const result={data:data[table],error:table===fail?new Error("fail"):null};
   const q={select(columns){call.columns=columns;return q},eq(){return q},single(){return Promise.resolve(result)},order(){return q},then(resolve){return Promise.resolve(result).then(resolve)}};
   return q;
 }}}
}
test("public preview reads only public settings and offers",async()=>{
 const {calls,client}=fakeDb(false);
 const result=await readPublicWebsite(client);
 assert.deepEqual(result.products,[]);
 assert.deepEqual(calls.map(c=>c.table),["website_settings","website_offers"]);
});
test("public catalogue queries explicit safe fields only and propagates load errors",async()=>{
 const {calls,client}=fakeDb(true);const r=await readPublicWebsite(client);
 assert.equal(r.products[0].id,"public-product");
 assert.equal(calls.find(c=>c.table==="website_products").columns,"id,brand,name,size_ml,bottles_per_pack,image_data");
 assert.ok(!calls.some(c=>c.table==="products"||c.table==="product_photos"));
 await assert.rejects(readPublicWebsite(fakeDb(true,"website_products").client));
});
test("Only permitted raster photos copied; package volume formatting",()=>{
 assert.equal(safePhoto("data:image/webp;base64,AA=="),"data:image/webp;base64,AA==");
 assert.equal(safePhoto("data:image/svg+xml;base64,AA=="),null);
 assert.equal(safePhoto("https://private.example/image.jpeg"),null);
 assert.equal(safePhoto("data:image/jpeg;base64,"+"A".repeat(160001)),null);
 assert.equal(formatVolume(500),"500 ml");
 assert.match(formatVolume(1500),/1[,.]5 L/);
});
