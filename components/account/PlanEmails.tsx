"use client";

import { useEffect, useState } from "react";
import { getSupabase } from "@/lib/supabase";

// Settings: plan emails (migration 104) -- the final opening and the plan
// being decided. No row means yes. Before 104 is applied the table does not
// exist (PGRST205) and the toggle stays out of the way.
export default function PlanEmails({ userId }: { userId: string }) {
  const [on, setOn] = useState<boolean | null>(null);
  const [missing, setMissing] = useState(false);
  const [error, setError] = useState(false);

  useEffect(() => {
    let live = true;
    void getSupabase().from("email_preferences").select("plan_updates").eq("user_id", userId).maybeSingle().then(({ data, error: readError }) => {
      if (!live) return;
      if (readError) { if (readError.code === "PGRST205") setMissing(true); else setError(true); return; }
      setOn(data?.plan_updates ?? true);
    });
    return () => { live = false; };
  }, [userId]);

  async function toggle() {
    if (on == null) return;
    const next = !on;
    setOn(next);
    const { data, error: writeError } = await getSupabase()
      .from("email_preferences")
      .upsert({ user_id: userId, plan_updates: next, updated_at: new Date().toISOString() }, { onConflict: "user_id" })
      .select("user_id");
    if (writeError || !data?.length) { setOn(!next); setError(true); }
  }

  if (missing) return null;
  return (
    <div className="settings-toggle">
      <label>
        <input type="checkbox" checked={on ?? true} disabled={on == null} onChange={() => void toggle()} />
        <span>Email me when a plan moves</span>
      </label>
      <small>When the final opens and when the group decides. Nothing else.</small>
      {error && <p role="alert">That setting didn’t load or save. Refresh to try again.</p>}
    </div>
  );
}
