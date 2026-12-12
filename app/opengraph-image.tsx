import { ImageResponse } from "next/og";
import { OG_SIZE, OgFrame, PALETTE, ogFonts } from "./_og/card";
import { ogPhotos } from "@/lib/og-photo";

export const runtime = "nodejs"; // og-photo reads public/ and re-encodes with sharp

// The site-wide share card: the front door's headline beside three real
// Dubai places. Static (no params, no request data), so Next renders it once
// at build. Wikimedia photos carry their credit on the card itself (CC BY /
// BY-SA require it wherever the photo appears).
export const alt = "Dealt: Dubai plans, without the group chat.";
export const size = OG_SIZE;
export const contentType = "image/png";

const PHOTOS = [
  "/venues/50000000-0000-0000-0000-000000000001.webp", // Al Qudra Lakes
  "/venues/81000000-0000-0000-0000-000000000001.webp", // Soho Garden Meydan
  "/venues/40000000-0000-0000-0000-000000000001.webp", // Kite Beach
];
const CREDIT = "Photos: JSPhotography2016 (CC BY-SA 4.0), Sakena (CC BY 2.0), MaryJaneB (CC BY-SA 4.0), Wikimedia Commons";

export default async function Image() {
  return new ImageResponse(
    (
      <OgFrame kicker="Dubai group plans" footer="Nine places · three rounds · one plan" photos={await ogPhotos(PHOTOS)} credit={CREDIT}>
        <div style={{ display: "flex", flexDirection: "column", alignItems: "flex-start", fontSize: 76, lineHeight: 1.04, letterSpacing: -3 }}>
          <span>Dubai plans,</span>
          <span>without the</span>
          <span style={{ borderBottom: `10px solid ${PALETTE.punch}`, lineHeight: 0.98 }}>group chat.</span>
        </div>
      </OgFrame>
    ),
    { ...size, fonts: await ogFonts() },
  );
}
