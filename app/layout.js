import "./globals.css";
import SiteBackground from "@/components/SiteBackground";
import PageShutter from "@/components/PageShutter";
import { Analytics } from "@vercel/analytics/next";

const basePath = (process.env.NEXT_PUBLIC_BASE_PATH || "").replace(/\/$/, "");
const siteUrl = process.env.NEXT_PUBLIC_SITE_URL || "https://bharatspace.co";

export const metadata = {
  metadataBase: new URL(siteUrl),
  title: "Bharat Space | India's First Multi-Mission EO & SAR Constellation",
  description:
    "High-resolution Earth Observation and SAR satellites, purpose-built for strategic defense and national resilience. Sub-90 minute revisit, across all of India.",
  alternates: {
    canonical: basePath || "/",
  },
  openGraph: {
    title: "Bharat Space | India's First Multi-Mission EO & SAR Constellation",
    description:
      "High-resolution Earth Observation and SAR satellites, purpose-built for strategic defense and national resilience. Sub-90 minute revisit, across all of India.",
    url: basePath || "/",
    siteName: "Bharat Space",
    type: "website",
  },
};

export const viewport = {
  width: "device-width",
  initialScale: 1,
};

export default function RootLayout({ children }) {
  return (
    <html lang="en">
      <body className="font-sans antialiased">
        <SiteBackground />
        <PageShutter />
        {children}
        <Analytics />
      </body>
    </html>
  );
}
