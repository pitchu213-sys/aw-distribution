"use client";
import {useEffect,useState} from "react";
import type {SupabaseClient} from "@supabase/supabase-js";
import Icon from "./driver-icons";
import d from "./driver.module.css";
export type PhotoMap=Record<string,string>;
export function useProductPhotos(client:SupabaseClient, only?:string){
 const [photos,setPhotos]=useState<PhotoMap>({});
 useEffect(()=>{let live=true;const q=client.from("product_photos").select("product_id,image_data");void (only?q.eq("product_id",only):q).then(r=>{if(live&&!r.error)setPhotos(Object.fromEntries((r.data??[]).map(x=>[x.product_id,x.image_data])))});return()=>{live=false}},[client,only]);return photos;
}
export function ProductPhoto({src,name,lang}:{src?:string;name:string;lang:"fr"|"ar"}){
 const [failed,setFailed]=useState(false);
 useEffect(()=>{setFailed(false)},[src]);
 return <div className={d.photo}>{src&&/^data:image\/(jpeg|webp);base64,/.test(src)&&!failed?<img src={src} alt={name} onError={()=>setFailed(true)}/>:<div className={d.photoEmpty}><Icon name="package" size={43}/><span>{lang==="fr"?"Photo à ajouter":"أضف الصورة"}</span></div>}</div>;
}
async function compressPhoto(file:File){
 if(file.size>15*1024*1024||!["image/jpeg","image/png","image/webp"].includes(file.type))throw Error("image");
 const url=URL.createObjectURL(file);
 try{
  const image=new Image();image.src=url;await image.decode();
  const canvas=document.createElement("canvas");canvas.width=400;canvas.height=320;const ctx=canvas.getContext("2d");if(!ctx)throw Error("canvas");ctx.fillStyle="#f5f8fa";ctx.fillRect(0,0,400,320);
  const scale=Math.min(388/image.width,308/image.height);const w=image.width*scale,h=image.height*scale;ctx.drawImage(image,(400-w)/2,(320-h)/2,w,h);
  for(const quality of [.85,.65,.45,.3]){const value=canvas.toDataURL("image/webp",quality);if(/^data:image\/(jpeg|webp);base64,/.test(value)&&value.length<=160000)return value}
  const value=canvas.toDataURL("image/jpeg",.45);if(value.length<=160000)return value;throw Error("size");
 }finally{URL.revokeObjectURL(url)}
}
export function PhotoEditor({client,id,lang}:{client:SupabaseClient;id:string;lang:"fr"|"ar"}){
 const photos=useProductPhotos(client,id);const [saved,setSaved]=useState<string>();const [busy,setBusy]=useState(false),[error,setError]=useState(false),[ok,setOk]=useState(false);
 const t=(fr:string,ar:string)=>lang==="fr"?fr:ar;
 return <div className={d.photoEditor}><ProductPhoto src={saved??photos[id]} name="Produit" lang={lang}/><div><label className={d.photoUpload}><Icon name="camera"/>{t("Photo du produit","صورة المنتج")}<input type="file" accept="image/jpeg,image/png,image/webp" disabled={busy} aria-label={t("Ajouter une photo","إضافة صورة")} onChange={async e=>{const file=e.target.files?.[0];e.target.value="";if(!file||busy)return;setBusy(true);setError(false);setOk(false);try{const image=await compressPhoto(file);const old=await client.from("product_photos").select("product_id").eq("product_id",id).maybeSingle();if(old.error)throw old.error;const r=old.data?await client.from("product_photos").update({image_data:image}).eq("product_id",id).select("product_id"):await client.from("product_photos").insert({product_id:id,image_data:image}).select("product_id");if(r.error||r.data?.length!==1)throw Error("save");setSaved(image);setOk(true)}catch{setError(true)}finally{setBusy(false)}}}/></label><small>{busy?t("Envoi…","جارٍ الرفع…"):ok?t("Photo enregistrée","تم حفظ الصورة"):error?t("Photo non enregistrée. Réessayez.","لم تحفظ الصورة. أعد المحاولة."):t("JPEG, PNG ou WebP · choisissez le pack réel","اختر صورة الحزمة الحقيقية")}</small></div></div>
}
