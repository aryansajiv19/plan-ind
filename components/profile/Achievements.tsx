import { badges, weeklyStreak, type BadgeVisit } from "@/lib/badges";
import Challenges from "@/components/profile/Challenges";

/** A progress ring with the count inside: full and filled once earned. */
function Ring({ progress, goal, earned }: { progress: number; goal: number; earned: boolean }) {
  const r = 22;
  const c = 2 * Math.PI * r;
  return (
    <svg viewBox="0 0 52 52" width="52" height="52" aria-hidden="true" className="shrink-0">
      <circle cx="26" cy="26" r={r} fill={earned ? "var(--color-ink)" : "none"} stroke="var(--color-line)" strokeOpacity={earned ? 1 : 0.35} strokeWidth="4" />
      {!earned && progress > 0 && (
        <circle cx="26" cy="26" r={r} fill="none" stroke="var(--color-punch)" strokeWidth="4" strokeLinecap="round"
          strokeDasharray={`${(progress / goal) * c} ${c}`} transform="rotate(-90 26 26)" />
      )}
      {earned ? (
        <path d="M17 26.5l6 6 12-13" fill="none" stroke="var(--color-paper)" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round" />
      ) : (
        <text x="26" y="30.5" textAnchor="middle" fontSize="13" fontWeight="600" fill="var(--color-ink)">{progress}/{goal}</text>
      )}
    </svg>
  );
}

/**
 * Streak and badges (Duolingo's week streak, Untappd's badges), counted from
 * the visit log every render. Locked badges show how close you are.
 */
export default function Achievements({ visits, now }: { visits: BadgeVisit[]; now?: number }) {
  const streak = weeklyStreak(visits, now);
  const list = badges(visits, now);
  const earned = list.filter((b) => b.earned).length;
  return (
    <>
    <Challenges visits={visits} now={now} />
    <section aria-labelledby="achievements-title" className="grid gap-5">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <p className="eyebrow">Streak and badges</p>
          <h2 id="achievements-title" className="text-[length:var(--type-section)] font-medium leading-tight">
            {streak.weeks > 0 ? `${streak.weeks}-week streak` : "No streak yet"}
          </h2>
          <p className="text-sm text-muted">
            {streak.weeks === 0
              ? "Go out this week and log it to start one."
              : streak.atRisk
                ? "Nothing logged this week yet. Go out by Sunday to keep it."
                : "This week counts. See you next week."}
            {streak.best > streak.weeks && ` Best: ${streak.best} weeks.`}
          </p>
        </div>
        <p className="text-sm text-muted"><strong className="text-ink">{earned}</strong> of {list.length} badges</p>
      </div>
      <ul className="grid gap-3 [grid-template-columns:repeat(auto-fill,minmax(15rem,1fr))]">
        {list.map((badge) => (
          <li key={badge.key} className={`flex items-center gap-3 rounded-[18px] border p-3 ${badge.earned ? "border-ink/30 bg-card" : "border-line/30"}`}>
            <Ring progress={badge.progress} goal={badge.goal} earned={badge.earned} />
            <div className="min-w-0">
              <p className="font-semibold leading-snug">{badge.name}</p>
              <p className="text-sm leading-snug text-muted">{badge.detail}</p>
            </div>
            <span className="sr-only">{badge.earned ? "Earned" : `${badge.progress} of ${badge.goal}`}</span>
          </li>
        ))}
      </ul>
    </section>
    </>
  );
}
