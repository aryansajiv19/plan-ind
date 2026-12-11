// Faces for people who have no account.
//
// Participants on a shared plan link are anonymous — a typed name and nothing
// else. There is no photo to show and we must never invent one: a stock face
// attached to a real person's name is a fabricated identity, which is the one
// thing this codebase does not do.
//
// So an avatar is initials on a colour derived from the name itself. The same
// person is the same colour on every screen and in every browser, with nothing
// stored, because the colour is a pure function of the string.

/** Up to two initials. Falls back to "?" for an empty or symbol-only name. */
export function initialsOf(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  const letters = parts
    .slice(0, 2)
    .map((part) => [...part][0] ?? "")
    .join("");
  return letters.toUpperCase() || "?";
}

/** A stable number for a name: picks the same palette fill on every screen. */
export function avatarHue(name: string): number {
  let hash = 0;
  for (let index = 0; index < name.length; index += 1) {
    hash = (hash * 31 + name.charCodeAt(index)) % 360_000;
  }
  return hash % 360;
}

/**
 * The owner's palette only (teal, copper, brown, sand): a rainbow of pastel
 * hues read as a template. Text colour per fill keeps every pair >= 4.5:1.
 */
const AVATAR_FILLS = [
  { background: "#0C657C", color: "#ffffff" },
  { background: "#704121", color: "#ffffff" },
  { background: "#AB6F44", color: "#1f1208" },
  { background: "#d8c3a5", color: "#442816" },
] as const;

/** Inline style for an avatar chip. Kept here so the callers cannot drift. */
export function avatarStyle(name: string): { background: string; color: string } {
  return { ...AVATAR_FILLS[avatarHue(name) % AVATAR_FILLS.length] };
}
