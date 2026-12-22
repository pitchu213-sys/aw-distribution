import type {ReactNode} from "react";
const paths:Record<string,ReactNode>={
 home:<><path d="m3 10 9-7 9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z"/></>,
 users:<><circle cx="10" cy="7" r="4"/><path d="M3 21v-3a6 6 0 0 1 6-6h2a6 6 0 0 1 6 6v3M17 4a4 4 0 0 1 0 8m2 2a5 5 0 0 1 3 5v2"/></>,
 truck:<><path d="M2 5h13v12H2zM15 9h4l3 4v4h-7"/><circle cx="6" cy="18" r="2"/><circle cx="18" cy="18" r="2"/></>,
 package:<><path d="m3 7 9-4 9 4v10l-9 4-9-4zm0 0 9 4 9-4m-9 4v10M7.5 5l9 4"/></>,
 receipt:<><path d="M5 3h14v18l-3-2-4 2-4-2-3 2zM8 7h8M8 11h8M8 15h4"/></>,
 wallet:<><path d="M4 5h14a2 2 0 0 1 2 2v13H4a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM22 11h-7a3 3 0 0 0 0 6h7z"/><path d="M15 14h.1"/></>,
 user:<><circle cx="12" cy="7" r="4"/><path d="M4 21v-2a8 8 0 0 1 16 0v2"/></>,
 search:<><circle cx="10" cy="10" r="6"/><path d="m15 15 6 6"/></>,
 back:<path d="m15 5-7 7 7 7M8 12h13"/>,
 arrow:<path d="m9 5 7 7-7 7"/>,
 plus:<path d="M12 5v14M5 12h14"/>,minus:<path d="M5 12h14"/>,check:<path d="m5 12 4 4 10-10"/>,close:<path d="m6 6 12 12M18 6 6 18"/>,
 refresh:<><path d="M20 5v6h-6M4 19v-6h6"/><path d="M5 9a8 8 0 0 1 13-3l2 5M4 13l2 5a8 8 0 0 0 13-3"/></>,
 store:<><path d="M3 9 5 3h14l2 6M3 9h18v12H3zM9 21v-7h6v7"/></>,
 phone:<path d="M7 3 4 5c-2 8 7 17 15 15l2-3-5-4-2 2-5-5 2-2z"/>,
 pin:<><path d="M20 10c0 6-8 11-8 11S4 16 4 10a8 8 0 1 1 16 0z"/><circle cx="12" cy="10" r="2"/></>,
 cart:<><path d="M2 4h3l3 12h11l3-9H6"/><circle cx="9" cy="20" r="1.5"/><circle cx="18" cy="20" r="1.5"/></>,
 download:<><path d="M12 3v12m-5-5 5 5 5-5M3 17v4h18v-4"/></>,
 print:<><path d="M6 8V3h12v5M6 17H3V9h18v8h-3M6 14h12v7H6zM17 11h1"/></>,
 load:<><path d="M3 7h12v12H3zM15 12h5l2 3v4h-7M7 4h10m-3-3 3 3-3 3"/><circle cx="6" cy="20" r="1.5"/><circle cx="18" cy="20" r="1.5"/></>,
 camera:<><path d="M3 6h5l2-3h4l2 3h5v15H3z"/><circle cx="12" cy="13" r="4"/></>,
 logout:<><path d="M11 3H4v18h7M10 12h12m-5-5 5 5-5 5"/></>,
 cash:<><rect x="2" y="5" width="20" height="14" rx="2"/><circle cx="12" cy="12" r="3"/><path d="M5 8h1m12 8h1"/></>
};
export default function DriverIcon({name,size=22}:{name:string;size?:number}){return <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.65" strokeLinecap="round" strokeLinejoin="round" aria-hidden>{paths[name]??paths.package}</svg>}
