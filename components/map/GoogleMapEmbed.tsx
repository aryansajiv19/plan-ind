import { googleMapsUrl, type MappableVenue } from "@/lib/directions";

// Google's own map of a venue (owner, 2026-12-11: "just the Google Maps
// interface"). The keyless embed, so nothing is billed and no key is exposed;
// only the venue goes in the URL, never the viewer's position. Allowed by the
// frame-src https://www.google.com entry in proxy.ts. No referrer: a plan
// page's URL carries its id, which Google has no need for.
export default function GoogleMapEmbed({ venue }: { venue: MappableVenue }) {
  const where = venue.latitude != null && venue.longitude != null
    ? `${venue.latitude},${venue.longitude} (${venue.name})`
    : venue.address || `${venue.name}, ${venue.area}, Dubai`;
  const src = `https://www.google.com/maps?${new URLSearchParams({ q: where, z: "15", output: "embed" })}`;
  return (
    <figure className="gmap">
      <iframe src={src} title={`Map: ${venue.name} on Google Maps`} loading="lazy" referrerPolicy="no-referrer" />
      <figcaption>
        <a href={googleMapsUrl(venue)} target="_blank" rel="noopener noreferrer">Open in Google Maps</a>
      </figcaption>
    </figure>
  );
}
