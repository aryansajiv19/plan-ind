import { monthlyChallenges } from "@/lib/challenges";
import type { BadgeVisit } from "@/lib/badges";

/** This month's three challenges (Strava's monthly challenges), from the visit log. */
export default function Challenges({ visits, now }: { visits: BadgeVisit[]; now?: number }) {
  const month = monthlyChallenges(visits, now);
  const done = month.challenges.filter((c) => c.done).length;
  return (
    <section aria-labelledby="challenges-title" className="grid gap-4">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="eyebrow">{month.label} challenges</p>
          <h2 id="challenges-title" className="text-[length:var(--type-section)] font-medium leading-tight">
            {done === month.challenges.length ? "All three done this month." : `${done} of 3 done`}
          </h2>
        </div>
        <p className="text-sm text-muted">{month.daysLeft} {month.daysLeft === 1 ? "day" : "days"} left · new ones on the 1st</p>
      </div>
      <ul className="challenge-list grid gap-3 md:grid-cols-3">
        {month.challenges.map((c) => (
          <li key={c.key} className={`grid gap-2 rounded-[18px] border p-4 ${c.done ? "border-ink/30 bg-card" : "border-line/30"}`}>
            <div className="flex items-baseline justify-between gap-2">
              <p className="font-semibold leading-snug">{c.name}</p>
              <p className="text-sm font-semibold tabular-nums">{c.done ? "Done" : `${c.progress}/${c.goal}`}</p>
            </div>
            <p className="text-sm leading-snug text-muted">{c.detail}</p>
            <progress value={c.progress} max={c.goal} aria-label={`${c.name}: ${c.progress} of ${c.goal}`} />
          </li>
        ))}
      </ul>
    </section>
  );
}
