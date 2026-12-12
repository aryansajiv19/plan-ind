"use client";

import Image from "next/image";
import { createContext, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { CreditMark } from "@/components/PhotoCredit";
import CategoryArt from "@/components/CategoryArt";
import { canOptimiseImage } from "@/lib/image-src";
import type { PlacePhoto } from "@/lib/places/photo";
import type { PhotoSpot } from "@/lib/venue-photo";

// Google photos are billed per view, capped per day for the whole site (092:
// 1,500) and per visitor, and may not be cached (terms). Every surface shows
// them now (owner: every place has a picture); a refusal falls back to the
// category art, never an empty frame. A surface that must not spend the cap
// can still wrap itself in <NoGooglePhotos>.
const GooglePhotos = createContext(true);
export function NoGooglePhotos({ children, off = true }: { children: ReactNode; off?: boolean }) {
  return <GooglePhotos.Provider value={!off}>{children}</GooglePhotos.Provider>;
}
/** Whether this surface may show Google photos; pass it to hasVenuePhoto. */
export function useGooglePhotos() {
  return useContext(GooglePhotos);
}

// One request per spot per page view, shared by every card that shows it. A
// refusal resolves null. Only a rate-limit refusal (X-Quota: limited) is
// retried: the visitor limit is per minute (40), so scrolling Discover fast
// spent it and every later card kept its category art for good. The server
// refuses before calling Google, so a retry costs nothing billable.
const requests = new Map<string, Promise<PlacePhoto | null>>();
const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
async function fetchPhoto(spotId: string, tries = 3): Promise<PlacePhoto | null> {
  const response = await fetch(`/api/spots/${spotId}/photo`);
  if (response.ok && response.headers.get("X-Quota") === "limited" && tries > 1) {
    await wait(20_000 + Math.random() * 20_000); // spread the retries across the next minute
    return fetchPhoto(spotId, tries - 1);
  }
  return response.ok ? ((await response.json()) as PlacePhoto | null) : null;
}
function googlePhoto(spotId: string): Promise<PlacePhoto | null> {
  let request = requests.get(spotId);
  if (!request) {
    request = fetchPhoto(spotId).catch(() => null);
    requests.set(spotId, request);
  }
  return request;
}

/**
 * The venue's photo, filling its positioned parent. Our own licensed photo
 * first (optimised when it is ours); else the Google Places photo, fetched
 * once the card nears the viewport and loaded by the browser straight from
 * Google (the terms forbid our server caching it). Renders nothing without
 * either, so the card's own no-photo design shows.
 */
export default function VenuePhoto({
  spot,
  sizes,
  preload = false,
  fetchPriority,
  className = "object-cover",
}: {
  spot: PhotoSpot;
  sizes: string;
  preload?: boolean;
  /** "high" for the page's LCP image only. */
  fetchPriority?: "high";
  className?: string;
}) {
  const google = useGooglePhotos();
  if (spot.photo_url) {
    return (
      <>
        <Image
          src={spot.photo_url}
          alt=""
          fill
          sizes={sizes}
          preload={preload}
          fetchPriority={fetchPriority}
          className={className}
          unoptimized={!canOptimiseImage(spot.photo_url)}
        />
      </>
    );
  }
  if (google && spot.google_place_id) return <GooglePhoto spotId={spot.id} category={spot.category} cuisine={spot.cuisine} className={className} />;
  // No photo to show: the category's scene, so the box is never empty.
  return spot.category ? <CategoryArt category={spot.category} cuisine={spot.cuisine} /> : null;
}

function GooglePhoto({ spotId, category, cuisine, className }: { spotId: string; category?: string; cuisine?: string | null; className: string }) {
  const anchor = useRef<HTMLSpanElement>(null);
  const [photo, setPhoto] = useState<PlacePhoto | null>(null);

  useEffect(() => {
    const node = anchor.current;
    if (!node) return;
    let live = true;
    const observer = new IntersectionObserver(
      (entries) => {
        if (!entries.some((entry) => entry.isIntersecting)) return;
        observer.disconnect();
        void googlePhoto(spotId).then((result) => {
          if (live) setPhoto(result);
        });
      },
      { rootMargin: "300px" },
    );
    observer.observe(node);
    return () => {
      live = false;
      observer.disconnect();
    };
  }, [spotId]);

  const authors = photo?.attributions.map((author) => author.displayName).filter(Boolean).join(", ");
  return (
    <span ref={anchor} className="venue-photo" data-ready={photo ? "" : undefined}>
      {/* The scene sits underneath: it shows while Google answers, and stays
          when Google has no photo or the quota is spent. */}
      {category && <CategoryArt category={category} cuisine={cuisine} />}
      {photo ? (
        <>
          {/* A plain img: the optimiser would store Google's image on our server. */}
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={photo.photoUri}
            alt=""
            decoding="async"
            referrerPolicy="no-referrer"
            className={className}
            // A browser-cached answer can outlive Google's short-lived URL.
            onError={() => setPhoto(null)}
          />
          {/* Google's terms: show the photo's authors wherever it appears. */}
          <CreditMark text={`${authors ? `${authors} · ` : ""}Google Maps`} />
        </>
      ) : null}
    </span>
  );
}
