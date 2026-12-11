import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "ParentConnect",
  description: "ParentConnect school portal",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en">
      <body className="antialiased">
        {children}
        
      </body>
    </html>
  );
}
