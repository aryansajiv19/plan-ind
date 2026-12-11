import type { Metadata, Viewport } from "next";
import { Geist, Geist_Mono, Instrument_Serif } from "next/font/google";
import "./globals.css";

// Oryvia's type (owner, 2026-12-11): a geometric sans for everything, a mono
// for labels, and an italic serif for one accent phrase per heading.
const sans = Geist({ subsets: ["latin"], variable: "--font-sans", display: "swap" });
const mono = Geist_Mono({ subsets: ["latin"], variable: "--font-mono", display: "swap" });
const accentSerif = Instrument_Serif({ weight: "400", style: "italic", subsets: ["latin"], variable: "--font-accent", display: "swap" });

const DESCRIPTION = "Stop deciding, start doing. Pick a vibe, deal three spots, vote, let the app call it.";

export const metadata: Metadata = {
  // Absolute og:image URLs need a base. Unset, Next falls back to the Vercel
  // deployment URL (or localhost in dev), so a missing env costs nothing here.
  metadataBase: process.env.NEXT_PUBLIC_SITE_URL ? new URL(process.env.NEXT_PUBLIC_SITE_URL) : undefined,
  title: "Dealt | Dubai hangout decider",
  description: DESCRIPTION,
  // The unfurl a pasted link gets in WhatsApp/iMessage/Slack. The image is
  // app/opengraph-image.tsx; app/plan/[id]/layout.tsx replaces all of this
  // per plan (openGraph merges shallowly, so it restates siteName/type).
  openGraph: {
    type: "website",
    siteName: "Dealt",
    locale: "en_AE",
    title: "Dubai plans, without the group chat.",
    description: DESCRIPTION,
  },
  twitter: {
    card: "summary_large_image",
    title: "Dubai plans, without the group chat.",
    description: DESCRIPTION,
  },
  manifest: "/manifest.webmanifest",
  applicationName: "Dealt",
  appleWebApp: {
    // Installed from the home screen this runs without browser chrome, which
    // is what makes the fixed tab bar read as a tab bar and not a sticky div.
    capable: true,
    title: "Dealt",
    statusBarStyle: "default",
  },
  formatDetection: { telephone: false },
};

export const viewport: Viewport = {
  // interactiveWidget keeps the fixed tab bar above the software keyboard
  // instead of letting it be pushed off-screen while someone types a name.
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
  interactiveWidget: "resizes-content",
  themeColor: "#f2f2f2",
};

// Every page renders per request: proxy.ts issues a fresh CSP nonce on each
// one, and a page prerendered at build time carries no nonce, so the browser
// blocks all of its scripts. (The theme cookie read used to force this as a
// side effect; with one theme it is said outright.)
export const dynamic = "force-dynamic";

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="en"
      className={`h-full ${sans.variable} ${mono.variable} ${accentSerif.variable}`}
    >
      <body className="min-h-full flex flex-col">
        <div className="relative z-10 flex flex-1 flex-col">{children}</div>
      </body>
    </html>
  );
}
