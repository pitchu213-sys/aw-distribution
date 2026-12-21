import {test} from "node:test";
import assert from "node:assert/strict";
import {formatMoney,lineTotal,packSaleLine,toBaseQuantity,products,sales,trucks} from "./index.ts";
test("money is rendered as integer millimes",()=>{
  assert.equal(formatMoney(1234567),"1 234,567 DT");
  assert.equal(formatMoney(-10),"-0,010 DT");
  assert.throws(()=>formatMoney(0.1),RangeError);
});
test("totals are exact and invalid quantities rejected",()=>{
  assert.equal(lineTotal(150,4500),675000);
  assert.throws(()=>lineTotal(2.5,4000));
  assert.throws(()=>lineTotal(0,5000));
  assert.throws(()=>lineTotal(2,-1));
});
test("unit conversions use per-product settings",()=>{
  assert.equal(toBaseQuantity(1,"pallet",products[0]),504);
  assert.equal(toBaseQuantity(2,"pack",products[2]),24);
  assert.throws(()=>toBaseQuantity(1,"pack",{bottlesPerPack:0,packsPerPallet:1}));
});
test("demo aggregates are consistent",()=>{
  assert.equal(trucks.reduce((sum,t)=>sum+t.sales,0),sales.reduce((sum,s)=>sum+s.total,0));
  assert.equal(trucks[0].stockPacks,products.reduce((sum,p)=>sum+p.truck1Packs,0));
});

test("whole-pack sales invoice bottles at exact bottle prices",()=>{
  assert.deepEqual(packSaleLine(10,6,700),{quantity:60,pricePerBottle:700,amount:42000});
  assert.equal(packSaleLine(1,12,333).amount,3996);
  for(const packs of [0,-1,0.5])assert.throws(()=>packSaleLine(packs,6,700),RangeError);
  assert.throws(()=>packSaleLine(1,0,700),RangeError);
  assert.throws(()=>packSaleLine(1,6,0),RangeError);
  assert.throws(()=>packSaleLine(Number.MAX_SAFE_INTEGER,6,700),RangeError);
});
