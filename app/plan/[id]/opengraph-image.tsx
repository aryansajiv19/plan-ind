import { ImageResponse } from "next/og";
import { OG_SIZE, OgFrame, PALETTE, ogFonts } from "../../_og/card";
import { fetchPlanSharePreview } from "@/lib/share-preview-server";
import { shareCopy } from "@/lib/share-preview";
import { ogPhotos } from "@/lib/og-photo";

export const runtime = "nodejs"; // og-photo reads public/ and re-encodes with sharp

// The card a pasted plan link unfurls as in WhatsApp. Built only from
// plan_share_preview (062, photos from 102); with no preview (bad id, unknown
// or deleted plan, DB down) it renders the generic plan card, so this route
// always answers 200 image/png and never throws on data. A decided plan
// announces the winner; an open one shows its own places fanned like a hand.
export const alt = "A Dubai plan to vote on, on Dealt";
export const size = OG_SIZE;
export const contentType = "image/png";

export default async function Image({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const preview = await fetchPlanSharePreview(id);
  const copy = shareCopy(preview);
  const photos = await ogPhotos(preview?.photos ?? []);
  const headline = copy.winner ?? copy.title;
  const n = headline.length;
  const wide = photos.length === 0;
  const titleSize = n <= 16 ? (wide ? 104 : 88) : n <= 26 ? (wide ? 88 : 72) : n <= 40 ? 64 : 54;
  const headlineStyle = { display: "flex", fontSize: titleSize, lineHeight: 1.02, letterSpacing: -3, maxWidth: wide ? 1060 : 620 } as const;
  const sub = { display: "flex", fontSize: 30, color: PALETTE.muted, maxWidth: wide ? 1000 : 600 } as const;

  return new ImageResponse(
    copy.winner ? (
      <OgFrame kicker="Decided" footer={copy.host ? `${copy.host}. Tap to RSVP` : "Tap to RSVP"} photos={photos}>
        <div style={{ display: "flex", flexDirection: "column", gap: 18 }}>
          <div style={{ display: "flex", fontSize: 30, color: PALETTE.muted }}>We&apos;re going to</div>
          <div style={headlineStyle}>{copy.winner}</div>
          <div style={sub}>{[copy.details, copy.title].filter(Boolean).join(" · ")}</div>
        </div>
      </OgFrame>
    ) : (
      <OgFrame kicker={copy.host ?? "A plan on Dealt"} footer={copy.closes ? `Tap to vote · ${copy.closes}` : "Tap to vote"} photos={photos}>
        <div style={{ display: "flex", flexDirection: "column", gap: 18 }}>
          <div style={headlineStyle}>{copy.title}</div>
          <div style={sub}>{copy.state}</div>
        </div>
      </OgFrame>
    ),
    {
      ...size,
      fonts: await ogFonts(),
      // Not next/og's year-long immutable default: a plan is renamed, decided
      // or deleted, and a cached card would outlive it.
      headers: { "cache-control": "public, max-age=300", "x-robots-tag": "noindex" },
    },
  );
}
