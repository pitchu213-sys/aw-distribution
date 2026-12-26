import type {Metadata} from "next";
import CustomerAccount from "./account";
import "../customer-account.css";
export const metadata:Metadata={title:"Mon compte | AW Distribution",robots:{index:false,follow:false},referrer:"no-referrer"};
export default function Page(){return <CustomerAccount/>}
