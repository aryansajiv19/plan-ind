import Image from "next/image";
import Link from "next/link";
import { HERO_TILES } from "@/components/landing/heroTiles";
import { HeroToasts } from "@/components/landing/Interactive";
import { avatarStyle, initialsOf } from "@/lib/avatar";
import { SAMPLE_FRIENDS, SAMPLE_VOTER } from "@/components/demo/sampleDecision";

// The sample group from /demo/vote, mid-decision. Labelled as sample (house
// rule 1); the facts strip states how the product works, never usage numbers.
const SAMPLE_GROUP = [...SAMPLE_FRIENDS, SAMPLE_VOTER];
const FACTS = [
  ["9", "places dealt"],
  ["3", "quick rounds"],
  ["1", "plan, decided"],
  ["0", "group chats"],
] as const;

function Arrow() {
  return (
    <svg width="16" height="16" viewBox="0 0 16 16" fill="none" aria-hidden="true">
      <path d="M4 12 12 4M5.5 4H12v6.5" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

/**
 * The cover: one licensed Dubai photograph edge to edge in a rounded frame,
 * the line set on it, the two actions, a glass strip of how it works, and a
 * live-looking sample vote in the corner (Oryvia direction, owner 2026-12-11).
 */
export default function HomeHero() {
  return (
    <section id="top" className="cover" aria-labelledby="home-title">
      <div className="cover__frame">
        <Image src={HERO_TILES[0].photo} alt="" fill priority sizes="100vw" className="cover__photo" />
        <HeroToasts />

        <div className="cover__body">
          <p className="eyebrow eyebrow--glass">Dubai · group plans</p>
          <h1 id="home-title" className="cover__title">
            Dubai plans, <span className="accent">without the <mark>group chat.</mark></span>
          </h1>
          <p className="cover__deck">
            Dinner in DIFC or padel in Al Quoz. Set a budget, and the group picks from nine real places in three quick rounds.
          </p>
          <div className="cover__actions">
            {/* The product without an email leads: /demo/vote plays the whole journey on sample data. */}
            <Link href="/demo/vote" className="home-primary-cta">
              Try the demo <span className="cover__icon"><Arrow /></span>
            </Link>
            <a href="#plan-lab" className="home-secondary-cta">Start a plan</a>
          </div>
        </div>

        <div className="cover__foot">
          <dl className="cover__facts">
            {FACTS.map(([value, label]) => (
              <div key={label} className="cover__fact"><dt>{label}</dt><dd>{value}</dd></div>
            ))}
          </dl>

          <Link href="/demo/vote" className="cover__live" aria-label="Open the sample vote">
            <span className="cover__live-photo">
              <Image src={HERO_TILES[1].photo} alt="" fill sizes="5rem" />
            </span>
            <span className="cover__live-text">
              <small>Sample vote · round 2</small>
              <strong>Where are we eating Thursday?</strong>
              <span className="cover__live-meta">
                <span className="vote-face-stack" aria-hidden="true">
                  {SAMPLE_GROUP.map((name) => <span key={name} style={avatarStyle(name)}>{initialsOf(name)}</span>)}
                </span>
                4 of {SAMPLE_GROUP.length} have picked
              </span>
            </span>
          </Link>
        </div>
      </div>
    </section>
  );
}
