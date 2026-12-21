export type Language = "fr" | "ar";
export type Role = "admin" | "driver";
export type Unit = "bottle" | "pack" | "pallet";
export type Millimes = number;
export type Product = {id:string; brand:string; name:string; sizeMl:number; bottlesPerPack:number; packsPerPallet:number; salePriceBottle:Millimes; depotPacks:number; truck1Packs:number; truck2Packs:number; reorderPacks:number};
export type Customer = {id:string; name:string; area:string; debt:Millimes; defaultTruck:1|2; policy:"free"|"warn"|"block"};
export type Sale = {id:string; customer:string; truck:1|2; date:string; total:Millimes; paid:Millimes; status:"paid"|"partial"|"credit"};
export type Truck = {id:1|2; name:string; driver:string; stockPacks:number; sales:Millimes; received:Millimes; status:"open"|"closed"|"pending"};
export const palette = {navy:"#073B50",teal:"#008C99",sky:"#E8F4F5",background:"#F3F7F8",ink:"#143847",muted:"#647D85",white:"#fff",line:"#DBE7E9",green:"#167653",orange:"#A85A11"} as const;

export function formatMoney(amount:Millimes):string {
  if (!Number.isSafeInteger(amount)) throw new RangeError("Money must be an integer number of millimes");
  const sign = amount < 0 ? "-" : "";
  const val = Math.abs(amount);
  return sign + Math.floor(val/1000).toString().replace(/\B(?=(\d{3})+(?!\d))/g," ") + "," + String(val%1000).padStart(3,"0") + " DT";
}
export function lineTotal(qty:number, price:Millimes):Millimes {
  if (!Number.isSafeInteger(qty) || qty <= 0 || !Number.isSafeInteger(price) || price < 0) throw new RangeError("Invalid quantity or price");
  const value=qty*price; if (!Number.isSafeInteger(value)) throw new RangeError("Amount out of range"); return value;
}
// Pack-only sale: invoice quantity and unit price are expressed per bottle.
export function packSaleLine(packs:number,bottlesPerPack:number,pricePerBottle:Millimes){
  if(!Number.isSafeInteger(packs)||packs<=0||!Number.isSafeInteger(bottlesPerPack)||bottlesPerPack<=0||!Number.isSafeInteger(pricePerBottle)||pricePerBottle<=0) throw new RangeError("Invalid pack sale");
  const quantity=packs*bottlesPerPack;
  if(!Number.isSafeInteger(quantity)) throw new RangeError("Quantity out of range");
  return {quantity,pricePerBottle,amount:lineTotal(quantity,pricePerBottle)};
}
export function toBaseQuantity(count:number, unit:Unit, product:Pick<Product,"bottlesPerPack"|"packsPerPallet">):number {
  if (!Number.isSafeInteger(count) || count<0 || !Number.isSafeInteger(product.bottlesPerPack) || product.bottlesPerPack<=0 || !Number.isSafeInteger(product.packsPerPallet) || product.packsPerPallet<=0) throw new RangeError("Invalid quantity or unit conversion");
  const factor=unit==="bottle"?1:unit==="pack"?product.bottlesPerPack:unit==="pallet"?product.bottlesPerPack*product.packsPerPallet:0;
  if (!factor || !Number.isSafeInteger(factor*count)) throw new RangeError("Invalid unit");
  return count*factor;
}
// Synthetic demo data only. No client records or tax assumptions.
export const products: Product[] = [
  {id:"p1",brand:"Marwa",name:"Eau minérale 1,5 L",sizeMl:1500,bottlesPerPack:6,packsPerPallet:84,salePriceBottle:700,depotPacks:480,truck1Packs:62,truck2Packs:48,reorderPacks:75},
  {id:"p2",brand:"Meliti",name:"Eau minérale 1,5 L",sizeMl:1500,bottlesPerPack:6,packsPerPallet:84,salePriceBottle:683,depotPacks:210,truck1Packs:44,truck2Packs:30,reorderPacks:75},
  {id:"p3",brand:"Tijen",name:"Eau minérale 0,5 L",sizeMl:500,bottlesPerPack:12,packsPerPallet:60,salePriceBottle:400,depotPacks:56,truck1Packs:24,truck2Packs:40,reorderPacks:60},
  {id:"p4",brand:"Jannet",name:"Eau minérale 1,5 L",sizeMl:1500,bottlesPerPack:6,packsPerPallet:84,salePriceBottle:667,depotPacks:315,truck1Packs:70,truck2Packs:36,reorderPacks:75}
];
export const customers:Customer[]=[
  {id:"c1",name:"Épicerie Démo",area:"Zone Est",debt:350000,defaultTruck:1,policy:"warn"},
  {id:"c2",name:"Marché Démo",area:"Zone Sud",debt:0,defaultTruck:2,policy:"free"},
  {id:"c3",name:"Café Démo",area:"Zone Nord",debt:125000,defaultTruck:1,policy:"block"}
];
export const sales:Sale[]=[
  {id:"DEMO-001",customer:"Épicerie Démo",truck:1,date:"21/12/2026",total:124000,paid:100000,status:"partial"},
  {id:"DEMO-002",customer:"Marché Démo",truck:2,date:"21/12/2026",total:82000,paid:82000,status:"paid"},
  {id:"DEMO-003",customer:"Café Démo",truck:1,date:"21/12/2026",total:96000,paid:0,status:"credit"}
];
export const trucks:Truck[]=[1,2].map((id)=>({id:id as 1|2,name:"Camion 0"+id,driver:"Chauffeur démo "+id,stockPacks:products.reduce((s,p)=>s+(id===1?p.truck1Packs:p.truck2Packs),0),sales:sales.filter(s=>s.truck===id).reduce((a,s)=>a+s.total,0),received:sales.filter(s=>s.truck===id).reduce((a,s)=>a+s.paid,0),status:"open"}));
export function label(lang:Language, fr:string, ar:string){return lang==="ar"?ar:fr}
