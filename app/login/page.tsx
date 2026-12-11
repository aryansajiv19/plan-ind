import Image from "next/image";
import { HERO_TILES } from "@/components/landing/heroTiles";
import { redirect } from "next/navigation";
import Link from "next/link";
import AuthForm from "@/components/AuthForm";
import { getCurrentUser, planIdFromNext, safeNextPath } from "@/lib/auth";
import { fetchPlanSharePreview } from "@/lib/share-preview-server";

export default async function LoginPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; message?: string; next?: string }>;
}) {
  const [user, params] = await Promise.all([getCurrentUser(), searchParams]);
  const next = safeNextPath(params.next);
  // proxy.ts sends a signed-out visitor on a plan link here with
  // `?next=/plan/<id>`, so signing in returns them to the plan instead of
  // dropping them on /home.
  if (user) redirect(next);
  // Say which plan. The title comes from plan_share_preview (migration 062):
  // the keyless read that already builds this link's WhatsApp card, so it
  // shows nothing a link holder can't already see, and never a member-scoped
  // row. Null (bad id, deleted plan, timeout) falls back to generic copy.
  const planId = planIdFromNext(next);
  const preview = planId ? await fetchPlanSharePreview(planId) : null;
  const planTitle = preview?.title ?? null;
  const host = preview?.host_first_name ?? null;
  const decided = preview?.status === "decided";
  // Fixed copy only: echoing the param would let any link write the alert.
  const pageError = params.error === "google"
    ? "Google sign-in isn’t available right now. Use your email instead."
    : params.error || params.message
      ? "Sign-in did not finish. Please try again."
      : undefined;

  return (
    <main className="auth-shell">
      <div className="auth-frame">
        <section className="auth-intro auth-intro--photo" aria-labelledby="auth-title">
          {/* A real Dubai night (licensed, credited on /credits), not an empty panel. */}
          <Image src={HERO_TILES[0].photo} alt="" fill priority sizes="(min-width: 851px) 50vw, 100vw" />
          <Link href="/" className="auth-mark" aria-label="Dealt home">Dealt</Link>
          {planId ? (
            <>
              <h1 id="auth-title">
                {decided ? (host ? `${host}’s group has decided.` : "The group has decided.")
                  : host ? `${host} wants your vote.` : "A plan is waiting for you."}
              </h1>
              <p className="auth-copy">
                {planTitle ? `Sign in to ${decided ? "see" : "vote on"} “${planTitle}”. ` : ""}
                Continue with Google or get a code by email, and you’ll land right back on the plan.
              </p>
            </>
          ) : (
            <>
              <h1 id="auth-title">Dubai plans, <span className="accent">without the group chat.</span></h1>
              <p className="auth-copy">Nine real places, three quick rounds, one plan. Start one, or join the one your friends sent you.</p>
            </>
          )}
        </section>
        <section className="auth-panel" aria-label="Sign in or create an account">
          <div className="auth-panel__heading"><h2>Sign in or join</h2></div>
          <AuthForm pageError={pageError} next={next} />
        </section>
      </div>
    </main>
  );
}
