import type {MetadataRoute} from "next";
export default function manifest():MetadataRoute.Manifest {
 return {name:"AW Distribution",short_name:"AW Distribution",start_url:"/connexion",scope:"/",display:"standalone",background_color:"#f3f7f9",theme_color:"#073b50",icons:[{src:"/aw-icon.svg",sizes:"any",type:"image/svg+xml",purpose:"any"}]};
}
