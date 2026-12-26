import {createClient,type SupabaseClient} from "@supabase/supabase-js";
import {publicWebsiteClient} from "./website-data";
export type CustomerProfile={user_id:string;name:string;phone:string;address:string;requested_link:boolean;created_at:string;updated_at:string};
export type TrackedLine={brand:string;name:string;size_ml:number;bottles_per_pack:number;quantity:number;price_millimes:number|null};
export type TrackedOrder={reference:string;created_at:string;status:string;requested_date:string|null;total_packs:number;indicative_total_millimes:number|null;delivery_fee_millimes:number;items:TrackedLine[]};
export const customerColumns="user_id,name,phone,address,requested_link,created_at,updated_at";
export const trackingTokenValid=(token:string)=>/^[0-9a-f]{64}$/.test(token);
export function newTrackingToken(){return Array.from(crypto.getRandomValues(new Uint8Array(32)),b=>b.toString(16).padStart(2,"0")).join("")}
export const trackingPath=(token:string,lang:"fr"|"ar"="fr")=>"/site/suivi?lang="+lang+"#"+token;
export const normalizeStoredPhone=(v:string)=>{const digits=v.replace(/[^0-9]/g,"");return /^(00216|216)[0-9]{8}$/.test(digits)?digits.slice(-8):digits};
let accountClient:SupabaseClient|null=null;
// Unlike the staff session (sessionStorage), this has its own storage key.
// Never pass it to staff pages or public catalogue requests.
export function customerWebsiteClient():SupabaseClient|null{
 if(typeof window==="undefined")return null;
 if(accountClient)return accountClient;
 const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
 if(!url||!key?.startsWith("sb_publishable_"))return null;
 try{const u=new URL(url);if(u.protocol!=="https:"||!u.hostname.endsWith(".supabase.co")||u.username||u.password||u.pathname!=="/")return null;
 return accountClient=createClient(url,key,{auth:{storageKey:"aw-website-customer-v1",persistSession:true,autoRefreshToken:true,detectSessionInUrl:window.location.pathname.startsWith("/site/mon-compte"),flowType:"implicit"}})
 }catch{return null}
}
export async function readCustomerAccount(client:SupabaseClient):Promise<CustomerProfile|null>{
 const session=await client.auth.getSession();if(session.error||!session.data.session)return null;
 const user=await client.auth.getUser();if(user.error||!user.data.user)return null;
 const p=await client.from("website_customer_accounts").select(customerColumns).eq("user_id",user.data.user.id).maybeSingle();
 if(p.error)throw p.error;return p.data as CustomerProfile|null;
}
export async function trackGuestOrder(token:string,client=publicWebsiteClient()):Promise<TrackedOrder|null>{
 if(!trackingTokenValid(token)||!client)return null;
 const r=await client.rpc("website_track_order",{p_token:token});if(r.error)throw new Error("TRACK_UNAVAILABLE");
 return r.data as TrackedOrder|null;
}
export async function claimTrackedOrder(client:SupabaseClient,token:string):Promise<boolean>{
 if(!trackingTokenValid(token))return false;
 const r=await client.rpc("website_claim_order",{p_token:token});return !r.error&&r.data?.claimed===true;
}
export async function myTrackedOrders(client:SupabaseClient):Promise<TrackedOrder[]>{
 const r=await client.rpc("website_my_orders");if(r.error)throw new Error("ORDERS_UNAVAILABLE");return (r.data??[]) as TrackedOrder[];
}
