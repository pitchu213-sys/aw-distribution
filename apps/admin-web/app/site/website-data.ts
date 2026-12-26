import {createClient,type SupabaseClient} from "@supabase/supabase-js";
export type SiteSettings={
 id:number;catalogue_live:boolean;individuals_enabled:boolean;phone:string;
 zones_fr:string;zones_ar:string;hero_line1_fr:string;hero_line2_fr:string;hero_line1_ar:string;hero_line2_ar:string;hero_desc_fr:string;hero_desc_ar:string;
};
export type WebsiteProduct={id:string;brand:string;name:string;size_ml:number;bottles_per_pack:number;image_data:string|null};
export type WebsiteOffer={id:string;title_fr:string;title_ar:string;body_fr:string;body_ar:string;starts_on:string|null;ends_on:string|null;published:boolean};
export const safePhoto=(value:string|null|undefined):string|null=>value&&value.length<=160000&&/^data:image\/(jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(value)?value:null;
export const formatVolume=(ml:number)=>ml>=1000?(ml/1000).toLocaleString("fr-TN")+" L":ml+" ml";
export const settingsColumns="id,catalogue_live,individuals_enabled,phone,zones_fr,zones_ar,hero_line1_fr,hero_line2_fr,hero_line1_ar,hero_line2_ar,hero_desc_fr,hero_desc_ar";
export const productColumns="id,brand,name,size_ml,bottles_per_pack,image_data";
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
 const [products,offers]=await Promise.all([
 config.catalogue_live?client.from("website_products").select(productColumns).order("brand").order("name"):Promise.resolve({data:[],error:null}),
 client.from("website_offers").select(offerColumns).order("starts_on",{ascending:false,nullsFirst:false})
 ]);
 if(products.error||offers.error)throw new Error("catalogue");
 return {settings:config,products:products.data as unknown as WebsiteProduct[],offers:offers.data as unknown as WebsiteOffer[]};
}
