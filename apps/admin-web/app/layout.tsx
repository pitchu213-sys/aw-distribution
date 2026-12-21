import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "AW Distribution — Administration",
  description: "Gestion des achats, stocks, tournées et ventes.",
};
export default function RootLayout({children}: Readonly<{children: React.ReactNode}>) {
  return <html lang="fr"><body>{children}</body></html>;
}
