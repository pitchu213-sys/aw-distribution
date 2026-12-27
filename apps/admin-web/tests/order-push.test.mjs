import test from "node:test";
import assert from "node:assert/strict";
import vm from "node:vm";
import {readFileSync} from "node:fs";
const source=readFileSync(new URL("../public/aw-sw.js",import.meta.url),"utf8");
const id="11111111-1111-4111-8111-111111111111";
function worker(existing=false){
 const handlers={},record={};
 const client={url:"https://example.invalid/connexion",focus:async()=>{record.focus=true},postMessage:(msg)=>{record.message=msg}};
 vm.runInNewContext(source,{self:{location:{origin:"https://example.invalid"},registration:{showNotification:async(title,options)=>{record.title=title;record.options=options}},addEventListener:(type,fn)=>handlers[type]=fn},clients:{matchAll:async()=>existing?[client]:[],openWindow:async url=>{record.open=url}},URL});
 return {handlers,record};
}
test("order notification displays a generic message and opens the order route",async()=>{
 const {handlers,record}=worker();let promise;
 handlers.push({data:{json:()=>({tag:"aw-order-"+id,body:"private information must not render"})},waitUntil:p=>promise=p});await promise;
 assert.equal(record.options.body,"Nouvelle commande en ligne à traiter.");
 assert.equal(record.options.tag,"aw-order-"+id);
 handlers.notificationclick({notification:{data:record.options.data,close(){}},waitUntil:p=>promise=p});await promise;
 assert.equal(record.open,"/connexion?awOrders=1");
});
test("existing window focuses without interrupting an active truck operation; older alerts still work",async()=>{
 const {handlers,record}=worker(true);let promise;
 handlers.notificationclick({notification:{data:{url:"/connexion?awOrders=1"},close(){}},waitUntil:p=>promise=p});await promise;
 assert.equal(record.focus,true);assert.equal(record.message.type,"AW_ORDER_ALERT");
 handlers.push({data:{json:()=>({tag:"aw-vehicle-"+id})},waitUntil:p=>promise=p});await promise;
 assert.match(record.options.body,/véhicule/);
 assert.equal(record.options.data.url,"/connexion");
});
