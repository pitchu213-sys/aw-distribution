import type {Metadata} from "next";
import TrackOrder from "./tracking";
import "../customer-account.css";
export const metadata:Metadata={title:"Suivi de commande | AW Distribution",robots:{index:false,follow:false},referrer:"no-referrer"};
export default function Page(){return <TrackOrder/>}
