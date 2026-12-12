// The friends' feed (migration 103): recent visits by you and your friends,
// each with its likes and comments. Everything reads under the caller's RLS,
// so the feed holds exactly the visits "read permitted visits" allows.

import type { PersonCard, Spot, VisitComment } from "../types";
import { getSupabase } from "../supabase";
import { PERSON_FIELDS, type Db, type ListRead } from "./shared";

export interface FeedComment extends VisitComment {
  person: PersonCard | null;
}

export interface FeedItem {
  id: string;
  person: PersonCard | null;
  spot: Pick<Spot, "id" | "name" | "area" | "category" | "cuisine" | "photo_url" | "photo_attribution" | "google_place_id"> | null;
  visited_at: string;
  note: string | null;
  group_label: string | null;
  likes: number;
  liked: boolean;
  comments: FeedComment[];
}

const FEED_SELECT = `
  id, visited_at, note, group_label, person_id,
  person:people(${PERSON_FIELDS}),
  spot:spots(id,name,area,category,cuisine,photo_url,photo_attribution,google_place_id),
  likes:visit_likes(person_id),
  comments:visit_comments(id, visit_id, person_id, body, created_at, person:people(${PERSON_FIELDS}))
`;

interface RawFeedRow {
  id: string;
  visited_at: string;
  note: string | null;
  group_label: string | null;
  person_id: string;
  person: PersonCard | null;
  spot: FeedItem["spot"];
  likes: { person_id: string }[] | null;
  comments: FeedComment[] | null;
}

/**
 * Newest first. `me` marks which likes are the caller's. `missing` is true
 * when 103 is not applied yet (PostgREST knows no visit_likes relation):
 * the feed hides itself rather than reporting a failure nobody can fix.
 */
export async function getFriendFeed(me: string, limit = 30, db: Db = getSupabase()): Promise<ListRead<FeedItem> & { missing: boolean }> {
  const { data, error } = await db
    .from("visits")
    .select(FEED_SELECT)
    .order("visited_at", { ascending: false })
    .order("id", { ascending: false })
    .order("created_at", { referencedTable: "comments", ascending: false })
    .limit(20, { referencedTable: "comments" }) // latest 20 per post; one chatty friend can't bloat the feed
    .limit(limit);
  if (error) return { rows: [], failed: error.code !== "PGRST200", missing: error.code === "PGRST200" };
  const rows = (data as unknown as RawFeedRow[]).map((row) => ({
    id: row.id,
    person: row.person,
    spot: row.spot,
    visited_at: row.visited_at,
    note: row.note,
    group_label: row.group_label,
    likes: row.likes?.length ?? 0,
    liked: Boolean(row.likes?.some((like) => like.person_id === me)),
    comments: [...(row.comments ?? [])].sort((a, b) => a.created_at.localeCompare(b.created_at)),
  }));
  return { rows, failed: false, missing: false };
}

/** Like or unlike. True when the database took it (a 0-row write is a refusal). */
export async function setVisitLike(visitId: string, me: string, liked: boolean, db: Db = getSupabase()): Promise<boolean> {
  const { data, error } = liked
    ? await db.from("visit_likes").upsert({ visit_id: visitId, person_id: me }, { onConflict: "visit_id,person_id", ignoreDuplicates: true }).select("visit_id")
    : await db.from("visit_likes").delete().eq("visit_id", visitId).eq("person_id", me).select("visit_id");
  // ignoreDuplicates answers [] for an existing like: already liked is still liked.
  return !error && (liked || (data?.length ?? 0) > 0);
}

/** The new comment, or null when it was refused. */
export async function addVisitComment(visitId: string, me: string, body: string, db: Db = getSupabase()): Promise<FeedComment | null> {
  const text = body.trim().slice(0, 280);
  if (!text) return null;
  const { data, error } = await db
    .from("visit_comments")
    .insert({ visit_id: visitId, person_id: me, body: text })
    .select(`id, visit_id, person_id, body, created_at, person:people(${PERSON_FIELDS})`)
    .single();
  return error || !data ? null : (data as unknown as FeedComment);
}

export async function deleteVisitComment(commentId: string, db: Db = getSupabase()): Promise<boolean> {
  const { data, error } = await db.from("visit_comments").delete().eq("id", commentId).select("id");
  return !error && (data?.length ?? 0) > 0;
}
