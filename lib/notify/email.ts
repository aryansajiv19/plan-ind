// What a plan email says (migration 104's outbox rows). Pure: no I/O, so the
// wording, the escaping and the links are unit-tested.

export interface OutboxRow {
  id: number;
  kind: "final_open" | "decided";
  plan_id: string;
  title: string;
  deadline: string | null;
  event_time: string | null;
  winner_name: string | null;
  winner_area: string | null;
  recipients: string[];
}

export interface PlanEmail {
  subject: string;
  text: string;
  html: string;
}

const escape = (value: string) =>
  value.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

/** "Thu 18 Dec, 8:00 pm", Dubai time. */
export function dubaiTime(iso: string): string {
  return new Intl.DateTimeFormat("en-GB", {
    weekday: "short", day: "numeric", month: "short", hour: "numeric", minute: "2-digit", hour12: true, timeZone: "Asia/Dubai",
  }).format(new Date(iso));
}

/** Subject, plain text and HTML for one outbox row. `origin` is the app's URL. */
export function planEmail(row: OutboxRow, origin: string): PlanEmail {
  const link = `${origin}/plan/${row.plan_id}`;
  const settings = `${origin}/home?view=profile`;
  const title = row.title.trim() || "Your plan";
  const lines =
    row.kind === "final_open"
      ? {
          subject: `The final is open: ${title}`,
          lead: `${title}: three places made it through. Pick the one you want.`,
          detail: row.deadline ? `Voting closes ${dubaiTime(row.deadline)}.` : null,
          cta: "Vote in the final",
        }
      : {
          subject: row.winner_name ? `You're going to ${row.winner_name}` : `${title} is decided`,
          lead: row.winner_name
            ? `${title}: the group picked ${row.winner_name}${row.winner_area ? ` in ${row.winner_area}` : ""}.`
            : `${title} is decided.`,
          detail: row.event_time ? `${dubaiTime(row.event_time)}.` : null,
          cta: "See the plan and RSVP",
        };
  const footer = "You get this because you're in this plan on Dealt. Turn plan emails off in your profile:";
  const text = [lines.lead, lines.detail, "", `${lines.cta}: ${link}`, "", footer, settings].filter((l) => l !== null).join("\n");
  const html = `<div style="font-family:system-ui,-apple-system,sans-serif;color:#3f230b;max-width:32rem">
<p style="font-size:18px;line-height:1.4;margin:0 0 8px">${escape(lines.lead)}</p>
${lines.detail ? `<p style="margin:0 0 20px;color:#6f5139">${escape(lines.detail)}</p>` : ""}
<p style="margin:0 0 28px"><a href="${escape(link)}" style="display:inline-block;background:#3f230b;color:#f2f2f2;padding:12px 20px;border-radius:999px;text-decoration:none;font-weight:600">${escape(lines.cta)}</a></p>
<p style="font-size:13px;color:#6f5139">${escape(footer)} <a href="${escape(settings)}" style="color:#6f5139">profile settings</a>.</p>
</div>`;
  return { subject: lines.subject, text, html };
}
