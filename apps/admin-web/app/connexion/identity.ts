import {createClient, type SupabaseClient} from "@supabase/supabase-js";

// The trial uses the emails of manually provisioned Auth accounts. Production
// username resolution and provisioning remain server-only; no real addresses
// or passwords are committed to the repository.
export function testEmail(value:string): string | null {
  const normalized=value.trim().toLowerCase();
  return normalized.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalized) ? normalized : null;
}

export type Profile = {user_id:string; username:string; display_name:string; role:"admin"|"driver"; active:boolean};
export type Truck = {id:string; code:string; name:string; active:boolean};
export type Location = {id:string; code:string; name:string; kind:"depot"|"truck"|"transit"; truck_id:string|null; active:boolean};
export type Assignment = {id:string; truck_id:string; driver_id:string; started_at:string; ended_at:string|null};
export type Identity = {profile:Profile; trucks:Truck[]; locations:Location[]; assignments:Assignment[]};
export const storageKey="aw-identity-demo-v1";

// Intentionally require the modern publishable key; never accept a service
// role JWT/secret key here. This URL and key are public deployment settings.
export function makeIdentityClient(): SupabaseClient | null {
  const url=process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url||!key||!key.startsWith("sb_publishable_")) return null;
  try{
    const parsed=new URL(url);
    if(parsed.protocol!=="https:"||!parsed.hostname.endsWith(".supabase.co")||parsed.username||parsed.password||parsed.pathname!=="/") return null;
    return createClient(url,key,{auth:{storage:window.sessionStorage,storageKey,persistSession:true,autoRefreshToken:true,detectSessionInUrl:false}});
  }catch{return null}
}

export class IdentityError extends Error {
  constructor(public readonly reason:"not-authorized"|"unavailable"){super(reason)}
}
export async function readIdentity(client:SupabaseClient):Promise<Identity|null>{
  const session=await client.auth.getSession();
  if(session.error) throw new IdentityError("unavailable");
  if(!session.data.session) return null;
  // Do not trust the local session's user object for authorization.
  const user=await client.auth.getUser();
  if(user.error||!user.data.user) throw new IdentityError("not-authorized");
  const profileResult=await client.from("profiles").select("user_id,username,display_name,role,active").eq("user_id",user.data.user.id).maybeSingle();
  if(profileResult.error) throw new IdentityError("unavailable");
  const profile=profileResult.data as Profile|null;
  if(!profile||!profile.active||(profile.role!=="admin"&&profile.role!=="driver")) throw new IdentityError("not-authorized");
  // The database, not the UI, scopes each result set via RLS. No elevated
  // credential is used; no truck ID is accepted from a form or URL.
  const [trucks,locations,assignments]=await Promise.all([
    client.from("trucks").select("id,code,name,active").order("code"),
    client.from("locations").select("id,code,name,kind,truck_id,active").order("code"),
    client.from("driver_assignments").select("id,truck_id,driver_id,started_at,ended_at").order("started_at",{ascending:false}),
  ]);
  if(trucks.error||locations.error||assignments.error) throw new IdentityError("unavailable");
  const identity={profile,trucks:trucks.data as Truck[],locations:locations.data as Location[],assignments:assignments.data as Assignment[]};
  // A second defensive check detects a backend scope regression rather than
  // displaying data from another truck to a driver.
  if(profile.role==="driver"){
    const active=identity.assignments.filter(a=>a.driver_id===profile.user_id&&a.ended_at===null);
    if(active.length>1||identity.trucks.length>1||
      identity.assignments.some(a=>a.driver_id!==profile.user_id||a.ended_at!==null)||
      identity.trucks.some(t=>!t.active||!active.some(a=>a.truck_id===t.id))||
      identity.locations.some(l=>l.kind!=="truck"||!l.active||!identity.trucks.some(t=>t.id===l.truck_id))
    )throw new IdentityError("not-authorized");
  }
  return identity;
}
