import test from "node:test";
import assert from "node:assert/strict";
import {readPublicWebsite,safePhoto,formatVolume,parsePublicPrice,normalizePhone,submitGuestOrder} from "../app/site/website-data.ts";
function fakeDb(live,fail="",orders=false){
 const calls=[];
 const data={website_settings:{id:1,catalogue_live:live,orders_enabled:orders},website_products:[{id:"public-product",name:"Pack",brand:"QA",size_ml:1500,bottles_per_pack:6}],website_offers:[],website_delivery_zones:[{id:"zone",active:true,min_pro_packs:4,min_home_packs:2}]};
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
 assert.equal(calls.find(c=>c.table==="website_products").columns,"id,brand,name,size_ml,bottles_per_pack,image_data,public_price_millimes");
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

test("active intake reads zones, price parser is precise, and guest phone is normalized",async()=>{
 const {calls,client}=fakeDb(true,"",true);
 const r=await readPublicWebsite(client);assert.equal(r.zones[0].min_pro_packs,4);
 assert.ok(calls.some(x=>x.table==="website_delivery_zones"));
 assert.equal(parsePublicPrice("4,250"),4250);assert.equal(parsePublicPrice(""),null);assert.equal(parsePublicPrice("0"),undefined);assert.equal(parsePublicPrice("12.1234"),undefined);
 assert.equal(normalizePhone("+216 29 000 000"),"29000000");
});
test("guest intake uses a single bounded RPC, not table writes or client supplied price",async()=>{
 let seen;const payload={p_request_id:"request",p_name:"QA",p_phone:"00000000",p_audience:"pro",p_zone_id:"zone",p_address:"QA address",p_notes:"",p_requested_date:null,p_items:[{id:"listing",quantity:4}]};
 const result=await submitGuestOrder({rpc(name,args){seen={name,args};return Promise.resolve({data:{reference:"WEB-1234567890ABCDEF",total_packs:4,indicative_total_millimes:16800},error:null})}},payload);
 assert.equal(seen.name,"website_submit_order");assert.deepEqual(seen.args,payload);assert.equal(result.total_packs,4);
 await assert.rejects(submitGuestOrder({rpc(){return Promise.resolve({error:{message:"ORDER_MINIMUM"}})}},payload),/ORDER_MINIMUM/);
});
test("tracked guest intake forwards only the private token and request snapshot",async()=>{
 const token="a".repeat(64),payload={p_request_id:"request",p_name:"QA",p_phone:"00000000",p_audience:"pro",p_zone_id:"zone",p_address:"QA address",p_notes:"",p_requested_date:null,p_items:[{id:"listing",quantity:4}]};let seen;
 const r=await submitGuestOrder({rpc(name,args){seen={name,args};return Promise.resolve({data:{reference:"WEB-1234567890ABCDEF",total_packs:4,indicative_total_millimes:16800}})}},payload,token);
 assert.equal(seen.name,"website_submit_order_tracking");assert.deepEqual(seen.args,{...payload,p_tracking_token:token});assert.equal(r.tracking_token,token);
});
