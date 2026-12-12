/**
 * The shared frame for both generated share images (app/opengraph-image.tsx
 * and app/plan/[id]/opengraph-image.tsx). `_og` is a private folder: nothing
 * here is a route.
 *
 * The site's one white ground and the owner's palette, copied from
 * app/styles/tokens.css because ImageResponse (Satori) cannot read CSS
 * variables. Change them there, change them here. Fonts: Satori reads
 * TTF/OTF/WOFF, not WOFF2, so Geist ships as a static TTF in public/fonts.
 */
import { readFile } from "node:fs/promises";
import { join } from "node:path";
import type { ReactNode } from "react";

export const OG_SIZE = { width: 1200, height: 630 };

export const PALETTE = {
  paper: "#f2f2f2",
  ink: "#3f230b", // brown: text and the dark tiles
  muted: "#6f5139",
  punch: "#ce9963", // sand: fills only
  line: "#9f7652",
  blue: "#7d9bbc",
};

const font = (file: string) => readFile(join(process.cwd(), "public/fonts", file));

export async function ogFonts() {
  return [{ name: "Geist", data: await font("geist-400.ttf"), weight: 400 as const, style: "normal" as const }];
}

/** The nav's logo: a brown tile with a sand dot, then the wordmark. */
function Mark() {
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 16 }}>
      <div style={{ display: "flex", alignItems: "center", justifyContent: "center", width: 48, height: 48, borderRadius: 12, background: PALETTE.ink }}>
        <div style={{ display: "flex", width: 16, height: 16, borderRadius: 8, background: PALETTE.punch }} />
      </div>
      <div style={{ display: "flex", fontSize: 30, letterSpacing: 5, color: PALETTE.ink }}>DEALT</div>
    </div>
  );
}

/** Up to three photos, fanned like a dealt hand. Data URIs only (see og-photo). */
function Hand({ photos }: { photos: string[] }) {
  const tilt = photos.length === 1 ? [0] : photos.length === 2 ? [-5, 5] : [-8, 0, 8];
  return (
    <div style={{ display: "flex", position: "relative", width: 470, height: 630, alignItems: "center", justifyContent: "center" }}>
      {photos.map((src, i) => (
        // eslint-disable-next-line @next/next/no-img-element -- Satori draws <img>, not next/image
        <img
          key={src.slice(-40) + i}
          src={src}
          width={250}
          height={340}
          alt=""
          style={{
            position: "absolute",
            left: 90 + (i - (photos.length - 1) / 2) * 100,
            top: 130 + (i === 1 ? -20 : 10),
            objectFit: "cover",
            borderRadius: 24,
            border: "6px solid #fafaf9",
            transform: `rotate(${tilt[i]}deg)`,
            boxShadow: "0 20px 40px rgba(63, 35, 11, 0.28)",
          }}
        />
      ))}
    </div>
  );
}

/**
 * The card: logo and a chip on top, the headline, a footer pill. With photos
 * the text takes the left and the hand the right; without, the text spans.
 */
export function OgFrame({ kicker, children, footer, photos = [], credit }: { kicker: string; children: ReactNode; footer: string; photos?: string[]; credit?: string }) {
  return (
    <div style={{ width: "100%", height: "100%", display: "flex", background: PALETTE.paper, color: PALETTE.ink, fontFamily: "Geist" }}>
      <div style={{ display: "flex", flexDirection: "column", justifyContent: "space-between", flex: 1, minWidth: 0, padding: photos.length ? "56px 0 52px 64px" : "56px 64px 52px" }}>
        <div style={{ display: "flex", flexDirection: "column", gap: 28 }}>
          <Mark />
          <div style={{ display: "flex", alignItems: "center", gap: 12, alignSelf: "flex-start", padding: "10px 20px", borderRadius: 999, background: "#e4e9ef", fontSize: 22, letterSpacing: 2, textTransform: "uppercase" }}>
            <div style={{ display: "flex", width: 10, height: 10, borderRadius: 5, background: PALETTE.punch }} />
            {kicker}
          </div>
        </div>
        {children}
        <div style={{ display: "flex", flexDirection: "column", gap: 14 }}>
          <div style={{ display: "flex", alignSelf: "flex-start", padding: "16px 28px", borderRadius: 16, background: PALETTE.ink, color: PALETTE.paper, fontSize: 28 }}>
            {footer}
          </div>
          {credit && <div style={{ display: "flex", maxWidth: 600, fontSize: 14, color: PALETTE.muted }}>{credit}</div>}
        </div>
      </div>
      {photos.length > 0 && <Hand photos={photos} />}
    </div>
  );
}
