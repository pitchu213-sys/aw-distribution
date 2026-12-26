import type { Metadata } from "next";
import Landing from "./landing";
import "./site.css";

export const metadata: Metadata = {
  title: "AW Distribution | Distribution d'eau à Ezzahra",
  description: "Découvrez les marques d'eau distribuées par AW Distribution et préparez votre demande de commande.",
  robots: { index: false, follow: false },
};

export default function SitePage() {
  return <Landing />;
}
