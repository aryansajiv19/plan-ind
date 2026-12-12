"use client";

import { useState } from "react";
import Link from "next/link";
import VenuePhoto from "@/components/VenuePhoto";
import { avatarStyle, initialsOf } from "@/lib/avatar";
import type { FeedComment, FeedItem } from "@/lib/social/reactions";

/** "2h", "3d", "12 Nov": how long ago, the way feeds say it. */
export function ago(iso: string, now = Date.now()): string {
  const minutes = Math.max(0, Math.round((now - new Date(iso).getTime()) / 60000));
  if (minutes < 60) return `${Math.max(1, minutes)}m`;
  if (minutes < 60 * 24) return `${Math.round(minutes / 60)}h`;
  if (minutes < 60 * 24 * 7) return `${Math.round(minutes / 1440)}d`;
  return new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", timeZone: "Asia/Dubai" }).format(new Date(iso));
}

function Heart({ filled }: { filled: boolean }) {
  return (
    <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" fill={filled ? "currentColor" : "none"} stroke="currentColor" strokeWidth="1.8" strokeLinejoin="round">
      <path d="M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.6-7 10-7 10Z" />
    </svg>
  );
}

function Avatar({ name, size = "h-10 w-10 text-sm" }: { name: string; size?: string }) {
  return (
    <span className={`grid shrink-0 place-items-center rounded-full font-semibold ${size}`} style={avatarStyle(name)} aria-hidden="true">
      {initialsOf(name)}
    </span>
  );
}

/**
 * One visit as a post: who went where, the place's photo, their note, then
 * a like and the comments (Strava's kudos, Beli's feed). The parent owns the
 * writes, so the demo can run this on local state and the app on the database.
 */
export default function FeedPost({
  item,
  me,
  onLike,
  onComment,
  onDeleteComment,
  ownsVisit = false,
}: {
  item: FeedItem;
  me: string;
  onLike: (liked: boolean) => void;
  /** Resolves false when the comment was refused, so the text stays in the box. */
  onComment: (body: string) => Promise<boolean>;
  onDeleteComment: (comment: FeedComment) => void;
  ownsVisit?: boolean;
}) {
  const [draft, setDraft] = useState("");
  const [posting, setPosting] = useState(false);
  const [showAll, setShowAll] = useState(false);
  const name = item.person?.display_name ?? "A friend";
  const comments = showAll ? item.comments : item.comments.slice(-2);

  async function post(event: React.FormEvent) {
    event.preventDefault();
    if (!draft.trim() || posting) return;
    setPosting(true);
    if (await onComment(draft)) setDraft("");
    setPosting(false);
  }

  return (
    <article className="overflow-hidden rounded-[22px] border border-line/40 bg-card">
      <header className="flex items-center gap-3 p-4">
        <Avatar name={name} />
        <p className="min-w-0 text-sm leading-snug">
          <strong className="font-semibold">{name}</strong> went to{" "}
          {item.spot ? <Link href={`/place/${item.spot.id}`} className="font-semibold underline-offset-4 hover:underline">{item.spot.name}</Link> : "somewhere new"}
          <span className="block text-xs text-muted">
            {[item.spot?.area, item.group_label, ago(item.visited_at)].filter(Boolean).join(" · ")}
          </span>
        </p>
      </header>

      {item.spot && (
        <div className="relative mx-2 aspect-[16/10] overflow-hidden rounded-[16px] bg-ink">
          <VenuePhoto spot={item.spot} sizes="(min-width: 900px) 36rem, 92vw" />
        </div>
      )}

      {item.note && <p className="px-4 pt-3 text-[0.95rem] leading-relaxed">{item.note}</p>}

      <div className="flex items-center gap-1 px-2 pt-2">
        <button
          type="button"
          aria-pressed={item.liked}
          aria-label={item.liked ? "Unlike" : "Like"}
          onClick={() => onLike(!item.liked)}
          className={`inline-flex min-h-11 items-center gap-1.5 rounded-full px-3 text-sm font-semibold ${item.liked ? "text-punch-text" : "text-ink"}`}
        >
          <Heart filled={item.liked} /> {item.likes > 0 && item.likes}
        </button>
        <span className="text-sm text-muted">
          {item.comments.length > 0 ? `${item.comments.length} ${item.comments.length === 1 ? "comment" : "comments"}` : ""}
        </span>
      </div>

      {item.comments.length > 0 && (
        <ul className="grid gap-2 px-4 pt-1">
          {item.comments.length > 2 && !showAll && (
            <li>
              <button type="button" className="inline-flex min-h-11 items-center text-sm text-muted underline underline-offset-4" onClick={() => setShowAll(true)}>
                View all {item.comments.length} comments
              </button>
            </li>
          )}
          {comments.map((comment) => {
            const author = comment.person?.display_name ?? "Someone"; // a friend of theirs you are not friends with
            return (
              <li key={comment.id} className="flex items-start gap-2 text-sm leading-snug">
                <Avatar name={author} size="h-7 w-7 text-[0.7rem]" />
                <p className="min-w-0 flex-1 pt-1 [overflow-wrap:anywhere]">
                  <strong className="font-semibold">{author}</strong> {comment.body}
                </p>
                {(comment.person_id === me || ownsVisit) && (
                  <button type="button" className="inline-flex min-h-11 items-center px-2 text-xs text-muted underline underline-offset-4" onClick={() => onDeleteComment(comment)}>
                    Delete
                  </button>
                )}
              </li>
            );
          })}
        </ul>
      )}

      <form onSubmit={post} className="flex items-center gap-2 p-4 pt-3">
        <label className="sr-only" htmlFor={`comment-${item.id}`}>Add a comment</label>
        <input
          id={`comment-${item.id}`}
          value={draft}
          onChange={(event) => setDraft(event.target.value)}
          maxLength={280}
          placeholder="Add a comment"
          className="min-h-11 min-w-0 flex-1 rounded-full border border-line/50 bg-transparent px-4 text-sm"
        />
        <button type="submit" disabled={!draft.trim() || posting} className="min-h-11 rounded-full bg-ink px-4 text-sm font-semibold text-paper disabled:opacity-40">
          Post
        </button>
      </form>
    </article>
  );
}
