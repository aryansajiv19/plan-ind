import SettingsBlock from "@/components/account/SettingsBlock";
import WrappedRecap from "@/components/account/WrappedRecap";
import type { VisitStats } from "@/components/account/useVisitStats";
import { initialsOf } from "@/lib/avatar";
import type { PlannedWith } from "@/lib/social";
import type { ProfileVisit, WrappedSummary, WrappedSummaryError } from "@/lib/types";
import PersonalityCard from "@/components/profile/PersonalityCard";
import Achievements from "@/components/profile/Achievements";
import { planPersonality } from "@/lib/personality";

export default function ProfileTab({
  name,
  emoji,
  personId,
  stats,
  plannedWith,
  wrappedSummary,
  wrappedUnavailable,
  visits,
}: {
  name: string;
  emoji: string | null;
  personId: string | null;
  stats: VisitStats;
  plannedWith: PlannedWith[];
  wrappedSummary: WrappedSummary | null;
  wrappedUnavailable: WrappedSummaryError | null;
  visits: ProfileVisit[];
}) {
  return (
    <section className="demo-view" aria-labelledby="profile-title">
      <header className="demo-profile-head">
        <span className={`demo-profile-avatar${emoji ? " demo-profile-avatar--emoji" : ""}`} aria-hidden="true">{emoji ?? initialsOf(name)}</span>
        <div><p className="eyebrow">Profile</p><h1 id="profile-title">{name}</h1><p>Dubai</p></div>
      </header>

      {/* Personality, city pattern and recap wait for a few visits (owner, 2026-12-11). */}
      {stats.total >= 3 && (
        <PersonalityCard
          name={name}
          personality={planPersonality(
            visits.map((v) => ({
              visitedAt: v.visited_at,
              spotId: v.spot_id,
              category: v.spot?.category ?? null,
              cuisine: v.spot?.cuisine ?? null,
              area: v.spot?.area ?? null,
              crewSize: v.companions.length + 1,
              fromPlan: v.plan_id !== null,
            })),
          )}
        />
      )}

      <SettingsBlock name={name} emoji={emoji} personId={personId} />

      <div className="demo-profile-stats">
        <span><strong>{stats.places}</strong> places</span>
        <span><strong>{stats.total}</strong> visits</span>
        <span><strong>{plannedWith.length}</strong> went out with</span>
      </div>

      <Achievements
        visits={visits.map((v) => ({
          visitedAt: v.visited_at,
          spotId: v.spot_id,
          category: v.spot?.category ?? null,
          area: v.spot?.area ?? null,
          companions: v.companions.map((c) => c.person?.id ?? c.name),
          fromPlan: v.plan_id !== null,
        }))}
      />

      {stats.areas.length > 0 ? (
        <section className="demo-city-pattern" aria-labelledby="city-pattern-title">
          <div className="demo-city-pattern__lead">
            <h2 id="city-pattern-title">{stats.areas[0].name} is {stats.areas[0].share}% of your city.</h2>
            <p>Counted from the {stats.total} {stats.total === 1 ? "visit" : "visits"} in your log.</p>
          </div>
          <div className="demo-area-list">
            {stats.areas.slice(0, 5).map((area) => (
              <div key={area.name}>
                <div><span>{area.name}</span><strong>{area.share}%</strong></div>
                <progress value={area.share} max="100" aria-label={`${area.name}, ${area.share}% of visits`} />
                <small>{area.visits} {area.visits === 1 ? "visit" : "visits"}</small>
              </div>
            ))}
          </div>
        </section>
      ) : (
        <p className="demo-empty">Log a few visits from a decided plan and your Dubai pattern shows up here.</p>
      )}
      {stats.total >= 3 && (
        <WrappedRecap
          name={name}
          summary={wrappedSummary}
          unavailable={wrappedUnavailable}
        />
      )}
      <nav className="legal-links" aria-label="Legal">
        <a href="/terms">Terms</a>
        <a href="/privacy">Privacy</a>
      </nav>
    </section>
  );
}
