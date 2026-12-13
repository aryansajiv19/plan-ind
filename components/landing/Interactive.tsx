"use client";

import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion, useInView, useReducedMotion } from "motion/react";
import { HERO_TILES } from "@/components/landing/heroTiles";
import { SAMPLE_FRIENDS, SAMPLE_POOLS } from "@/components/demo/sampleDecision";
import { DUBAI_ORIGINS } from "@/lib/dubai-areas";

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

// The radar: real bearings and distances from Downtown, 30 km to the rim.
const CENTRE = { latitude: 25.1972, longitude: 55.2744 };
const R = 240;
const KM = R / 30;
function project(lat: number, lng: number) {
  const dx = (lng - CENTRE.longitude) * Math.cos((CENTRE.latitude * Math.PI) / 180) * 111.32;
  const dy = (lat - CENTRE.latitude) * 110.57;
  return { x: 260 + dx * KM, y: 260 - dy * KM, km: Math.hypot(dx, dy) };
}
const AREAS = DUBAI_ORIGINS.flatMap((o) => (o.coordinates ? [{ name: o.label, ...project(o.coordinates.latitude, o.coordinates.longitude) }] : []))
  .filter((a) => a.km <= 30)
  // A label only where it won't sit on one already placed.
  .map((a, i, all) => ({ ...a, labelled: !all.slice(0, i).some((b) => Math.abs(b.y - a.y) < 14 && Math.abs(b.x - a.x) < 90) }));
const PINGS = POOL.flatMap((s) => (s.latitude != null && s.longitude != null ? [{ name: s.name, ...project(s.latitude, s.longitude) }] : []));

/** Dubai on one radar: areas as dots, the sample deal's nine as pings. */
export function DubaiRadar() {
  const { ref, step } = useCycle(PINGS.length, 1400);
  return (
    <section className="section radar" aria-labelledby="radar-title">
      <div>
        <p className="eyebrow">The city</p>
        <h2 id="radar-title">All of Dubai, <span className="accent">on one radar.</span></h2>
        <p className="promises__lede">The deal reaches as far as the group will go: set a start point and a distance, and only places inside it are dealt.</p>
        <p className="mono radar__live"><span className="hero-toast__dot" />Sample deal · {PINGS[step]?.name}</p>
      </div>
      <div ref={ref} className="radar__dial" aria-hidden="true">
        <span className="radar__sweep" />
        <svg viewBox="0 0 520 520">
          {[5, 10, 20, 30].map((km) => (
            <g key={km}>
              <circle cx="260" cy="260" r={km * KM} className="radar__ring" />
              <text x={256} y={260 - km * KM + 14} textAnchor="end" className="radar__km">{km} KM</text>
            </g>
          ))}
          <path d="M260 20V500M20 260H500" className="radar__ring" />
          {AREAS.map((a) => (
            <g key={a.name}>
              <circle cx={a.x} cy={a.y} r="3.5" className="radar__area" />
              {a.labelled && <text x={a.x + 8} y={a.y + 4} className="radar__label">{a.name}</text>}
            </g>
          ))}
          {PINGS.map((p, i) => (
            <circle key={p.name} cx={p.x} cy={p.y} r={i === step ? 9 : 5} className={i === step ? "radar__ping is-on" : "radar__ping"} />
          ))}
          <circle cx="260" cy="260" r="7" className="radar__centre" />
        </svg>
      </div>
    </section>
  );
}

const KINDS = [
  { tile: HERO_TILES[0], label: "Dinner", line: "From skewers in Dubai Hills to a table in DIFC." },
  { tile: HERO_TILES[1], label: "Beach clubs", line: "Sun, a pool and a long afternoon, 21+ where the law says so." },
  { tile: HERO_TILES[2], label: "Outdoors", line: "Lakes, desert and the drive out of the city." },
  { tile: HERO_TILES[3], label: "By the water", line: "Dinner with the sea right there." },
  { tile: HERO_TILES[4], label: "Active", line: "Kite Beach, padel courts and somewhere to run." },
  { tile: HERO_TILES[5], label: "Nights out", line: "Late plans for the group that's still going." },
];

/** Kinds of night as columns; one opens at a time, on hover, tap or by itself. */
export function KindColumns() {
  const { ref, step, setStep, setPaused } = useCycle(KINDS.length, 3200);
  return (
    <section className="section" aria-labelledby="kinds-title">
      <div className="split-head">
        <div>
          <p className="eyebrow">Kinds of night</p>
          <h2 id="kinds-title">Six ways to spend it. <span className="accent">One group decision.</span></h2>
        </div>
        <p>Pick what the group feels like and the deal stays inside it.</p>
      </div>
      <div ref={ref} className="kinds" onMouseLeave={() => setPaused(false)}>
        {KINDS.map((k, i) => (
          <button
            key={k.label}
            type="button"
            className="kind"
            aria-expanded={i === step}
            onMouseEnter={() => { setPaused(true); setStep(i); }}
            onFocus={() => setStep(i)}
            onClick={() => setStep(i)}
          >
            <Image src={k.tile.photo} alt="" fill sizes="(min-width: 900px) 40rem, 90vw" />
            <span className="mono kind__index">{String(i + 1).padStart(2, "0")}</span>
            <strong className="kind__label">{k.label}</strong>
            <span className="kind__line">{k.line}<small className="mono">{k.tile.name}</small></span>
          </button>
        ))}
      </div>
    </section>
  );
}
