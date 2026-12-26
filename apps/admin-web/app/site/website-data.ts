import {createClient,type SupabaseClient} from "@supabase/supabase-js";
export type SiteSettings={
 id:number;catalogue_live:boolean;orders_enabled:boolean;customer_accounts_enabled:boolean;individuals_enabled:boolean;phone:string;
 zones_fr:string;zones_ar:string;hero_line1_fr:string;hero_line2_fr:string;hero_line1_ar:string;hero_line2_ar:string;hero_desc_fr:string;hero_desc_ar:string;
};
export type WebsiteProduct={id:string;brand:string;name:string;size_ml:number;bottles_per_pack:number;image_data:string|null;public_price_millimes:number|null};
export type WebsiteOffer={id:string;title_fr:string;title_ar:string;body_fr:string;body_ar:string;starts_on:string|null;ends_on:string|null;published:boolean};
export const safePhoto=(value:string|null|undefined):string|null=>value&&value.length<=160000&&/^data:image\/(jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(value)?value:null;
export const formatVolume=(ml:number)=>ml>=1000?(ml/1000).toLocaleString("fr-TN")+" L":ml+" ml";
export const settingsColumns="id,catalogue_live,orders_enabled,customer_accounts_enabled,individuals_enabled,phone,zones_fr,zones_ar,hero_line1_fr,hero_line2_fr,hero_line1_ar,hero_line2_ar,hero_desc_fr,hero_desc_ar";
export const productColumns="id,brand,name,size_ml,bottles_per_pack,image_data,public_price_millimes";
export const offerColumns="id,title_fr,title_ar,body_fr,body_ar,starts_on,ends_on,published";
export function publicWebsiteClient():SupabaseClient|null{
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
 if(!url||!key?.startsWith("sb_publishable_"))return null;
 try{const u=new URL(url);if(u.protocol!=="https:"||!u.hostname.endsWith(".supabase.co")||u.username||u.password||u.pathname!=="/")return null;
 return createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:"aw-public-website"}})
 }catch{return null}
}
export async function readPublicWebsite(client:SupabaseClient){
 const settings=await client.from("website_settings").select(settingsColumns).eq("id",1).single();
 if(settings.error||!settings.data)throw new Error("settings");
 const config=settings.data as unknown as SiteSettings;
 const [products,offers,zones]=await Promise.all([
 config.catalogue_live?client.from("website_products").select(productColumns).order("brand").order("name"):Promise.resolve({data:[],error:null}),
 client.from("website_offers").select(offerColumns).order("starts_on",{ascending:false,nullsFirst:false}),
 config.orders_enabled?client.from("website_delivery_zones").select(zoneColumns).eq("active",true).order("name_fr"):Promise.resolve({data:[],error:null})
 ]);
 if(products.error||offers.error||zones.error)throw new Error("catalogue");
 return {settings:config,products:products.data as unknown as WebsiteProduct[],offers:offers.data as unknown as WebsiteOffer[],zones:zones.data as unknown as DeliveryZone[]};
}

export type DeliveryZone={id:string;name_fr:string;name_ar:string;min_pro_packs:number;min_home_packs:number;active:boolean};
export const zoneColumns="id,name_fr,name_ar,min_pro_packs,min_home_packs,active";
export const parsePublicPrice=(value:string):number|null|undefined=>{
 const v=value.trim().replace(",",".");if(!v)return null;
 if(!/^\d{1,6}(?:\.\d{1,3})?$/.test(v))return undefined;
 const [whole,decimal=""]=v.split(".");const amount=Number(whole)*1000+Number(decimal.padEnd(3,"0"));
 return amount>=1&&amount<=100000000?amount:undefined;
};
export const publicMoney=(millimes:number)=>new Intl.NumberFormat("fr-TN",{minimumFractionDigits:3,maximumFractionDigits:3}).format(millimes/1000)+" DT";
export const normalizePhone=(value:string)=>value.replace(/[\s-]/g,"").replace(/^\+216/,"");
export const todayTunis=()=>new Intl.DateTimeFormat("sv-SE",{timeZone:"Africa/Tunis",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
export type OrderRequest={p_request_id:string;p_name:string;p_phone:string;p_audience:"pro"|"home";p_zone_id:string;p_address:string;p_notes:string;p_requested_date:string|null;p_items:{id:string;quantity:number}[]};
export type OrderReceipt={reference:string;total_packs:number;indicative_total_millimes:number|null;tracking_token?:string;claimed?:boolean};
export async function submitGuestOrder(client:SupabaseClient,request:OrderRequest,trackingToken?:string):Promise<OrderReceipt>{
 const r=await client.rpc(trackingToken?"website_submit_order_tracking":"website_submit_order",trackingToken?{...request,p_tracking_token:trackingToken}:request);
 if(r.error)throw new Error(r.error.message||"ORDER_ERROR");
 if(!r.data||typeof r.data.reference!=="string"||!/^WEB-[0-9A-F]{16}$/.test(r.data.reference))throw new Error("ORDER_ERROR");
 return {...r.data,...(trackingToken?{tracking_token:trackingToken}:{})} as OrderReceipt;
}
