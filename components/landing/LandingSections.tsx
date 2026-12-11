import Image from "next/image";
import Link from "next/link";
import { HERO_TILES } from "@/components/landing/heroTiles";
import VenuePhoto from "@/components/VenuePhoto";
import { categoryLabel } from "@/lib/categories";
import { priceLabel } from "@/lib/price";
import { hasRealPhoto } from "@/lib/venue-photo";
import type { Spot } from "@/lib/types";

// Oryvia's landing sections, carrying Dealt's own content (owner, 2026-12-11:
// copy the design, not the words). Every fact here is true of the product.

export function ArrowIcon() {
  return (
    <svg width="14" height="14" viewBox="0 0 16 16" fill="none" aria-hidden="true">
      <path d="M4 12 12 4M5.5 4H12v6.5" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

function PinIcon() {
  return (
    <svg width="12" height="12" viewBox="0 0 16 16" fill="none" aria-hidden="true">
      <path d="M8 14.5s4.5-4.2 4.5-8a4.5 4.5 0 0 0-9 0c0 3.8 4.5 8 4.5 8Z" stroke="currentColor" strokeWidth="1.4" />
      <circle cx="8" cy="6.5" r="1.6" stroke="currentColor" strokeWidth="1.4" />
    </svg>
  );
}

/** Centred intro: chip, two-line heading, one paragraph, an underlined link. */
const AREAS = ["DIFC", "Jumeirah", "Al Quoz", "Dubai Marina", "JBR", "Downtown", "Al Seef", "Business Bay", "Palm Jumeirah", "Al Qudra", "City Walk", "Deira"];

/** A slow strip of the neighbourhoods the catalogue covers (decorative). */
export function AreaTicker() {
  const row = AREAS.map((a) => <span key={a}>{a}</span>);
  return (
    <div className="ticker" aria-hidden="true">
      <div className="ticker__track">{row}{row}</div>
    </div>
  );
}

export function LandingIntro() {
  return (
    <section className="intro" aria-labelledby="intro-title">
      {/* Oryvia's framed photos at the sides, joined by a dotted route with pins. */}
      <div className="intro__art" aria-hidden="true">
        <figure className="intro__frame intro__frame--left">
          <span className="intro__photo"><Image src={HERO_TILES[2].photo} alt="" fill sizes="14rem" /></span>
          <figcaption className="mono">{HERO_TILES[2].name}</figcaption>
        </figure>
        <figure className="intro__frame intro__frame--right">
          <span className="intro__photo"><Image src={HERO_TILES[4].photo} alt="" fill sizes="14rem" /></span>
          <figcaption className="mono">{HERO_TILES[4].name}</figcaption>
        </figure>
        <svg className="intro__route" viewBox="0 0 1160 200" preserveAspectRatio="none" fill="none">
          <path d="M40 150C260 40 420 190 580 110S900 20 1120 120" stroke="currentColor" strokeWidth="1.5" strokeDasharray="2 8" strokeLinecap="round" />
          <circle cx="40" cy="150" r="6" /><circle cx="580" cy="110" r="6" /><circle cx="1120" cy="120" r="6" />
        </svg>
      </div>
      <p className="eyebrow">Why Dealt</p>
      <h2 id="intro-title">One link in the group chat. <span className="accent">One place by the end.</span></h2>
      <p>
        Someone hosts, everyone gets the link. Nine real Dubai places, three to a round, one tap each.
        No polls to set up, no thread of maybes, no one stuck deciding for everyone.
      </p>
      <a href="#how" className="text-link">See how it works <ArrowIcon /></a>
    </section>
  );
}

/** Oryvia's journey card, as a place: inset photo with mono chips, then the facts. */
function PlaceCard({ spot }: { spot: Spot }) {
  const price = priceLabel(spot);
  return (
    <article className="place-card">
      <div className="place-card__photo">
        <VenuePhoto spot={spot} sizes="(min-width: 1100px) 17rem, (min-width: 640px) 45vw, 90vw" />
        <span className="chip chip--glass">{categoryLabel(spot.category)}</span>
        <span className="place-card__where"><PinIcon /> {spot.area}</span>
      </div>
      <div className="place-card__body">
        <h3>{spot.name}</h3>
        {(spot.description || spot.vibe) && <p>{spot.description || spot.vibe}</p>}
        <div className="place-card__foot">
          <span><small className="mono">{price ? "Per person" : "Category"}</small>{price ?? categoryLabel(spot.category)}</span>
          <Link href={`/place/${spot.id}`} className="round-arrow" aria-label={`Open ${spot.name}`}><ArrowIcon /></Link>
        </div>
      </div>
    </article>
  );
}

/** Split head (heading left, note and link right), then four place cards. */
export function PlaceRow({ spots }: { spots: Spot[] }) {
  // Prefer places with a stated price, so the card's foot carries a fact.
  const withPhoto = spots.filter((s) => hasRealPhoto(s, false));
  const four = [...withPhoto.filter((s) => priceLabel(s)), ...withPhoto.filter((s) => !priceLabel(s))].slice(0, 4);
  if (four.length < 4) return null; // an honest gap beats a half-empty row
  return (
    <section className="section" aria-labelledby="places-title">
      <div className="split-head">
        <div>
          <p className="eyebrow">The places</p>
          <h2 id="places-title">Places the whole group <span className="accent">will say yes to.</span></h2>
        </div>
        <div>
          <p>Curated Dubai spots, from dinner in DIFC to padel in Al Quoz, each with its area, vibe and price where known.</p>
          <a href="#right-now" className="text-link">See the catalogue <ArrowIcon /></a>
        </div>
      </div>
      <div className="place-row">{four.map((s) => <PlaceCard key={s.id} spot={s} />)}</div>
    </section>
  );
}

// One line icon per promise, drawn on a 16px grid.
const ICONS = [
  "M2.5 4.5h4v7h-4zM9.5 4.5h4v7h-4z", // the deal
  "M8 2.5a5.5 5.5 0 1 1-5.2 3.7M2.5 2.5v3.7h3.7", // rounds
  "M5.5 7a2 2 0 1 0 0-4 2 2 0 0 0 0 4ZM1.5 13c.5-2.3 2-3.5 4-3.5s3.5 1.2 4 3.5M11 7a1.7 1.7 0 1 0 0-3.4M12 9.7c1.3.4 2.2 1.5 2.5 3.3", // people
  "M8 1.8 13 3.6v4c0 3-2.1 5.4-5 6.6-2.9-1.2-5-3.6-5-6.6v-4L8 1.8Z", // shield
  "M8 14.5s4.5-4.2 4.5-8a4.5 4.5 0 0 0-9 0c0 3.8 4.5 8 4.5 8ZM8 8.1a1.6 1.6 0 1 0 0-3.2 1.6 1.6 0 0 0 0 3.2Z", // pin
  "M5 1.5h6a1 1 0 0 1 1 1v11a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1v-11a1 1 0 0 1 1-1ZM7 12.5h2", // phone
];

const PROMISES = [
  ["Nine real places", "Every one is open, in Dubai, and inside the budget you set."],
  ["Three quick rounds", "One pick each round. The group narrows nine to one in minutes."],
  ["Everyone gets a say", "Faces show who picked what, live, on any phone."],
  ["Ages respected", "18+ and 21+ places are only dealt to groups old enough for them."],
  ["The plan after the vote", "Who's coming, the booking and how to get there, in one place."],
  ["Nothing to install", "A link opens in the browser. No app, no download."],
] as const;

/** Oryvia's numbered list: mono index, icon tile, title, one line, hairlines. */
export function Promises() {
  return (
    <section className="section promises" aria-labelledby="promises-title">
      <div>
        <p className="eyebrow">What you get</p>
        <h2 id="promises-title">Six things every <span className="accent">plan comes with.</span></h2>
        <p className="promises__lede">Built for groups who would rather be out than arguing about where to go.</p>
      </div>
      <ol className="promises__list">
        {PROMISES.map(([title, line], i) => (
          <li key={title}>
            <span className="mono">{String(i + 1).padStart(2, "0")}</span>
            <span className="promises__tile" aria-hidden="true">
              <svg width="20" height="20" viewBox="0 0 16 16" fill="none"><path d={ICONS[i]} stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" strokeLinejoin="round" /></svg>
            </span>
            <span><strong>{title}</strong><small>{line}</small></span>
          </li>
        ))}
      </ol>
    </section>
  );
}

const FAQ = [
  ["Does everyone need an account?", "One quick sign-in with an email code. After that, every plan link opens straight to the vote."],
  ["What if the group ties?", "A tie is settled by a fixed draw, so every round still ends with one place."],
  ["What if someone never votes?", "Each round has a deadline. When it passes, the round closes with the votes that are in."],
  ["Can we pick a place ourselves?", "Yes. Pin a place you already like and it joins the nine."],
  ["Where do the places come from?", "A curated Dubai catalogue built from open map data, checked by hand."],
] as const;

/** Oryvia's FAQ: split, heading left, numbered disclosure rows right. */
export function Faq() {
  return (
    <section id="faq" className="section promises" aria-labelledby="faq-title">
      <div>
        <p className="eyebrow">Good to know</p>
        <h2 id="faq-title">Everything to know <span className="accent">before you deal.</span></h2>
        <p className="promises__lede">Still unsure? Try the demo; it plays a whole plan with a sample group.</p>
        <Link href="/demo/vote" className="text-link">Try the demo <ArrowIcon /></Link>
      </div>
      <div className="faq">
        {FAQ.map(([q, a], i) => (
          <details key={q}>
            <summary><span className="mono">Q.{String(i + 1).padStart(2, "0")}</span>{q}<span className="faq__plus" aria-hidden="true" /></summary>
            <p>{a}</p>
          </details>
        ))}
      </div>
    </section>
  );
}
