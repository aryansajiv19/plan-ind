"use client";

import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useInView, useReducedMotion } from "motion/react";
import { SAMPLE_FRIENDS, SAMPLE_POOLS } from "@/components/demo/sampleDecision";

// The landing's moving parts (owner, 2026-12-11: "capture the interest
// immediately", after the Reachwise template). Each one shows how Dealt
// works, on the /demo/vote sample group, labelled as a sample. Every loop
// runs only while on screen and stands still under reduced motion.

/** Ticks `count` steps every `ms` while the element is on screen. */
function useCycle(count: number, ms: number) {
  const ref = useRef<HTMLDivElement>(null);
  const inView = useInView(ref, { amount: 0.4 });
  const reduced = useReducedMotion();
  const [step, setStep] = useState(0);
  const [paused, setPaused] = useState(false);
  useEffect(() => {
    if (!inView || reduced || paused) return;
    const id = window.setInterval(() => setStep((s) => (s + 1) % count), ms);
    return () => window.clearInterval(id);
  }, [inView, reduced, paused, count, ms]);
  return { ref, step, setStep, setPaused };
}

const first = (name: string) => name.split(" ")[0];
const POOL = SAMPLE_POOLS.flat();
const TOASTS = [
  `${first(SAMPLE_FRIENDS[0])} picked ${POOL[2].name}`,
  `${first(SAMPLE_FRIENDS[2])} joined the plan`,
  "Round 2 of 3 is open",
  `${first(SAMPLE_FRIENDS[1])} picked ${POOL[4].name}`,
  `${first(SAMPLE_FRIENDS[3])} is in for Thursday`,
];

/** Notifications popping in over the cover, as the sample vote plays. */
export function HeroToasts() {
  const { ref, step } = useCycle(TOASTS.length, 2600);
  return (
    <div ref={ref} className="hero-toasts" aria-hidden="true">
      <AnimatePresence mode="popLayout">
        <motion.p
          key={step}
          className="hero-toast"
          initial={{ opacity: 0, y: 12, scale: 0.96 }}
          animate={{ opacity: 1, y: 0, scale: 1 }}
          exit={{ opacity: 0, y: -8 }}
          transition={{ type: "spring", duration: 0.5, bounce: 0 }}
        >
          <span className="hero-toast__dot" />{TOASTS[step]}<small>Sample</small>
        </motion.p>
      </AnimatePresence>
    </div>
  );
}

// Nine lit dots spread through the field, three of them, then one.
const DOTS = 432;
const NINE = [37, 81, 126, 170, 214, 259, 303, 347, 392];
const STAGES = [
  { lit: null, value: "All", label: "the catalogue", note: "Every curated place in Dubai that fits the night." },
  { lit: NINE, value: "9", label: "dealt", note: "Nine that match the budget, the distance and the ages, three to a round." },
  { lit: [NINE[1], NINE[4], NINE[7]], value: "3", label: "finalists", note: "Each round's favourite goes through to the final." },
  { lit: [NINE[4]], value: "1", label: "decided", note: "One place, picked by the group. Then who's coming and the ride." },
] as const;

/** The deal as a picture: the whole field of places narrowing to one. */
export function DealFunnel({ places }: { places: number | null }) {
  const { ref, step, setStep, setPaused } = useCycle(STAGES.length, 2200);
  const stage = STAGES[step];
  const lit = stage.lit as readonly number[] | null;
  return (
    <section id="how" className="funnel" aria-labelledby="funnel-title" onMouseEnter={() => setPaused(true)} onMouseLeave={() => setPaused(false)}>
      <div ref={ref} className="funnel__field" aria-hidden="true">
        {Array.from({ length: DOTS }, (_, i) => (
          <span key={i} className={lit == null ? "on" : lit.includes(i) ? "hit" : undefined} />
        ))}
      </div>
      <div className="funnel__copy">
        <p className="mono funnel__kicker"><span className="hero-toast__dot" />{places ? `${places} places in the catalogue` : "The catalogue"}</p>
        <h2 id="funnel-title" className="funnel__value">
          <AnimatePresence mode="popLayout">
            <motion.span key={step} initial={{ opacity: 0, y: 24 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -24 }} transition={{ duration: 0.35 }}>
              {step === 0 && places ? places : stage.value}
            </motion.span>
          </AnimatePresence>
          <small>{stage.label}</small>
        </h2>
        <p className="funnel__note">{stage.note}</p>
      </div>
      <div className="funnel__steps" role="group" aria-label="The four steps">
        {STAGES.map((s, i) => (
          <button key={s.label} type="button" aria-pressed={i === step} onClick={() => setStep(i)}>
            {String(i + 1).padStart(2, "0")} {s.label}
          </button>
        ))}
      </div>
    </section>
  );
}
