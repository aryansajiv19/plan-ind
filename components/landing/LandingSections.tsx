import Link from "next/link";

// Oryvia's landing sections, carrying Dealt's own content (owner, 2026-12-11:
// copy the design, not the words). Every fact here is true of the product.

export function ArrowIcon() {
  return (
    <svg width="14" height="14" viewBox="0 0 16 16" fill="none" aria-hidden="true">
      <path d="M4 12 12 4M5.5 4H12v6.5" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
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
