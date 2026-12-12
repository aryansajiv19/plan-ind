"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import FeedPost from "@/components/social/FeedPost";
import UnavailableState from "@/components/account/UnavailableState";
import { addVisitComment, deleteVisitComment, getFriendFeed, setVisitLike, type FeedItem } from "@/lib/social/reactions";

/**
 * The friends' feed on the Friends tab: your visits and your friends', newest
 * first, with likes and comments (migration 103). A like updates at once and
 * rolls back if the database refuses it; a failed first read says so instead
 * of showing an empty feed (lib/CLAUDE.md: empty is not refused).
 */
export default function FriendFeed({ me }: { me: string }) {
  const [items, setItems] = useState<FeedItem[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [missing, setMissing] = useState(false);

  useEffect(() => {
    let live = true;
    void getFriendFeed(me).then((read) => {
      if (!live) return;
      setMissing(read.missing);
      setFailed(read.failed);
      setItems(read.rows);
    });
    return () => { live = false; };
  }, [me]);

  const patch = (id: string, change: (item: FeedItem) => FeedItem) =>
    setItems((current) => current?.map((item) => (item.id === id ? change(item) : item)) ?? current);

  async function like(item: FeedItem, liked: boolean) {
    const flip = (on: boolean) => (row: FeedItem) => ({ ...row, liked: on, likes: row.likes + (on ? 1 : -1) });
    patch(item.id, flip(liked));
    if (!(await setVisitLike(item.id, me, liked))) patch(item.id, flip(!liked));
  }

  if (missing) return null; // 103 not applied yet: no feed, and no section around it
  return (
    <section aria-labelledby="feed-title" className="grid gap-4">
      <h2 id="feed-title" className="friends-panel__subhead">What your friends got up to</h2>
      {feedBody()}
    </section>
  );

  function feedBody() {
    if (failed) return <UnavailableState what="feed" />;
    if (!items) return <p className="text-sm text-muted" role="status">Loading the feed…</p>;
    if (items.length === 0) {
      return (
        <div className="demo-collection-empty">
          <strong>Nothing in the feed yet.</strong>
          <p>Log a night out and it shows here for your friends to like and comment on. Theirs show up here too.</p>
          <Link href="/home?view=been">Log a visit</Link>
        </div>
      );
    }
    return (
      <div className="grid max-w-[38rem] gap-5">
        {items.map((item) => (
          <FeedPost
            key={item.id}
            item={item}
            me={me}
            ownsVisit={item.person?.id === me}
            onLike={(liked) => void like(item, liked)}
            onComment={async (body) => {
              const comment = await addVisitComment(item.id, me, body);
              if (comment) patch(item.id, (row) => ({ ...row, comments: [...row.comments, comment] }));
              return Boolean(comment);
            }}
            onDeleteComment={async (comment) => {
              if (await deleteVisitComment(comment.id)) patch(item.id, (row) => ({ ...row, comments: row.comments.filter((c) => c.id !== comment.id) }));
            }}
          />
        ))}
      </div>
    );
  }
}
