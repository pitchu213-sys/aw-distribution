import test from "node:test";
import assert from "node:assert/strict";
import {dashboardNumbers,notices,noticeVersion,emptySnapshot,modules,dayDistance} from "../app/connexion/workspace-data.ts";
test("home uses company liquidity, original stock valuation and today's accrual margin",()=>{
 const g={today:"2026-12-23",available_millimes:100000,truck_cash_millimes:25000,stock_millimes:45000,customer_debt_millimes:8000,pending_handover_millimes:10000,series:[{day:"2026-12-22",sales:1000000,margin:300000,expenses:0,loss:0},{day:"2026-12-23",sales:50000,margin:19000,expenses:4000,loss:1000}]};
 assert.deepEqual(dashboardNumbers(g),{liquid:125000,stock:45000,total:170000,central:100000,truck:25000,sales:50000,margin:19000,expenses:4000,loss:1000,net:14000,debt:8000});
 assert.equal(dashboardNumbers(null).total,null);
});
test("notice priorities, overdue vs pending, reservations, scoped deep links",()=>{
 const n=notices({...emptySnapshot,
  global:{today:"2026-12-23",expenses:[{id:"e1",category_name:"Rent",amount_millimes:100,paid_millimes:0,pending_millimes:100,due_date:"2026-12-21",payments:[{id:"ep1",status:"pending",reference:"Q",cheque_due:"2026-12-25"}]},{id:"e2",category_name:"Phone",amount_millimes:100,paid_millimes:100,pending_millimes:0,due_date:"2026-12-01",payments:[]}]},
  fleet:{locations:[{id:"truck",name:"Camion 01"}],documents:[{id:"d1",location_id:"truck",category:"insurance",expires_on:"2026-12-22"}],closures:[{id:"h1",location_id:"truck",day:"2026-12-23",reviewed_at:null}],expenses:[]},
  supplier:{invoices:[{id:"s1",regularized:true,total_millimes:100,paid_millimes:0,pending_millimes:100,received_on:"2026-12-20",due_date:"2026-12-21",supplier_name:"Supplier",reference:"Test",payments:[{id:"sq1",status:"pending",reference:"Q",cheque_due:"2026-12-26"}]}]},
  stock:{locations:[],documents:[{id:"x",status:"pending",created_at:"2026-12-23T10:00:00Z"}],counts:[],products:[{id:"p",brand:"A",name:"B",active:true}],balances:[]}
 },"2026-12-23");
 assert.equal(n[0].id,"vehicle-doc:d1");assert.equal(n[0].priority,"urgent");assert.equal(n[0].target.id,"truck");
 assert.ok(n.some(n=>n.id==="supplier-cheque:sq1"));assert.ok(!n.some(n=>n.id==="supplier:s1"));assert.ok(!n.some(n=>n.id==="expense:e1"));assert.ok(n.some(n=>n.id==="expense-cheque:ep1"));assert.ok(!n.some(n=>n.id==="expense:e2"));assert.ok(n.some(n=>n.id==="handover:h1"));assert.ok(n.some(n=>n.id==="stock-empty:p"));
 assert.notEqual(noticeVersion(n[0]),noticeVersion({...n[0],priority:"action"}));assert.equal(dayDistance("2027-01-01","2026-12-31"),1);
});
test("all primary modules have unique, purposeful routes and bilingual labels",()=>{
 const actions=modules.flatMap(m=>m.actions);
 assert.equal(new Set(modules.map(m=>m.section)).size,9);assert.equal(actions.length,new Set(actions.map(a=>a.screen)).size);
 assert.ok(actions.every(a=>a.label.length===2&&a.description.length===2));
 assert.ok(actions.find(a=>a.screen==="capital"));assert.ok(actions.find(a=>a.screen==="supplierAccounts"));assert.ok(actions.find(a=>a.screen==="financialReport"));
 assert.deepEqual(modules.find(m=>m.section==="website").actions.map(a=>a.screen),["webCatalogue","webOffers","webSettings","webOrders","webZones","webCustomers"]);
});

test("new guest orders create admin action notices without storing customer personal data",()=>{
 const rows=notices({...emptySnapshot,webOrders:[{id:"order",reference:"WEB-TEST",created_at:"2026-12-26T12:00:00Z",status:"pending"}]},"2026-12-26");
 const n=rows.find(x=>x.id==="web-order:order");
 assert.equal(n.detail,"WEB-TEST");assert.deepEqual(n.target,{section:"website",screen:"webOrders",id:"order"});
});

test("pending truck funds create a scoped admin notice; approved funds do not",()=>{
 const pending={id:"fund1",location_id:"truck1",location_name:"Camion 01",amount_millimes:100000,status:"pending",source:"request",note:"fuel",review_note:null,created_at:"2026-12-27T07:00:00Z",reviewed_at:null};
 const rows=notices({...emptySnapshot,funds:{central_available_millimes:500000,funded_today_millimes:null,pending_count:1,requests:[pending,{...pending,id:"fund2",status:"approved"}]}},"2026-12-27");
 assert.equal(rows.length,1);
 assert.equal(rows[0].id,"truck-fund:fund1");
 assert.deepEqual(rows[0].target,{section:"fleet",screen:"handover",id:"truck1"});
 assert.match(rows[0].detail,/100.000 DT/);
});
