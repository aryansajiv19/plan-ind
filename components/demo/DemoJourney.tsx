"use client";

import { useState } from "react";
import DealReveal from "@/components/DealReveal";
import SampleVote from "@/components/demo/SampleVote";
import type { Spot } from "@/lib/types";
import VenuePhoto from "@/components/VenuePhoto";
import DemoLuna from "@/components/demo/DemoLuna";
import { SAMPLE_FRIENDS, SAMPLE_PLAN } from "@/components/demo/sampleDecision";
import type { DemoDeck } from "@/components/demo/demoDecks";
import { categoryMeta } from "@/lib/categories";

// /demo/vote end to end, signed out: pick a kind of night, watch nine get
// dealt, vote three rounds and a final with the sample group, then the
// decided plan. The composer's and the deal's own classes and components,
// so the demo looks like the product; nothing is fetched but the forecast.

const CONSTRAINTS = [
  `Up to AED ${SAMPLE_PLAN.budgetPerPerson} pp`,
  `Within ${SAMPLE_PLAN.radiusKm} km of ${SAMPLE_PLAN.originLabel}`,
  `${SAMPLE_FRIENDS.length + 1} people`,
];

export default function DemoJourney({ decks, eventTime }: { decks: DemoDeck[]; eventTime: string }) {
  const [stage, setStage] = useState<"compose" | "deal" | "vote">("vote"); // the demo opens mid-vote: the friends are already picking
  const [deck, setDeck] = useState(decks[0]);
  // Each tile's cover: its deck's first photographed place that no earlier
  // tile already uses (decks share venues); none left, its category art.
  const covers = decks.reduce<Spot[]>((picked, option) => {
    const used = new Set(picked.map((spot) => spot.id));
    const all = option.pools.flat();
    return [...picked, all.find((spot) => spot.photo_url && !used.has(spot.id)) ?? all[0]];
  }, []);
  // Each stage replaces the one above it, so it starts at the top of the page.
  const go = (next: typeof stage) => { setStage(next); window.scrollTo({ top: 0 }); };

  if (stage === "vote") return <SampleVote deck={deck} eventTime={eventTime} onReplay={() => go("compose")} />;

  if (stage === "deal") {
    return (
      <DealReveal constraints={CONSTRAINTS} code={categoryMeta(deck.key).code} cards={deck.pools.flat()} onShown={() => {}}>
        <button type="button" onClick={() => go("vote")} className="plan-submit mt-5 inline-flex w-full items-center justify-center">
          Start round one
        </button>
      </DealReveal>
    );
  }

  return (
    <section className="plan-form" aria-labelledby="demo-compose-heading">
      <h1 id="demo-compose-heading" className="font-display text-3xl tracking-tight sm:text-4xl">
        You and four friends. What kind of night?
      </h1>
      <p className="mt-2 max-w-2xl text-muted">
        Pick one and the app deals nine real Dubai places that fit, three per round. The friends are made up and vote on their own.
      </p>
      <fieldset className="mt-6">
        <legend className="plan-form__label">What kind of hangout?</legend>
        <div className="kind-tiles">
          {decks.map((option, i) => {
            const cover = covers[i];
            return (
              <button key={option.key} type="button" onClick={() => setDeck(option)} aria-pressed={deck.key === option.key} aria-label={option.label} className="kind-tile">
                {cover && <VenuePhoto spot={cover} sizes="(max-width: 640px) 50vw, 18rem" className="kind-tile__img" />}
                <span className="kind-tile__label">
                  <strong>{option.label}</strong>
                  <span>{option.pools.flat().length} places</span>
                </span>
              </button>
            );
          })}
        </div>
      </fieldset>
      <DemoLuna decks={decks} onPick={setDeck} />
      <ul className="mt-4 flex flex-wrap gap-1.5" aria-label="The sample plan's settings">
        {CONSTRAINTS.map((label) => (
          <li key={label} className="rounded-[var(--radius-control)] border border-line px-2.5 py-1 text-xs font-medium text-muted">{label}</li>
        ))}
      </ul>
      <button type="button" onClick={() => go("deal")} className="plan-submit mt-5 inline-flex w-full items-center justify-center">
        Deal nine
      </button>
    </section>
  );
}
