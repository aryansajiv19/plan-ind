import { readFile } from "node:fs/promises";
import { join } from "node:path";
import sharp from "sharp";

// A venue photo for a share image (app/_og). Satori draws PNG and JPEG but
// not WebP, and every photo of ours is a .webp in public/venues, so the file
// is read from disk and re-encoded as a small JPEG data URI. Only our own
// /venues/<uuid> files are accepted: the path comes from a database row, and
// nothing outside that folder is ever read. Any failure answers null and the
// card simply has one photo fewer.
const VENUE_PATH = /^\/venues\/[0-9a-f-]{36}\.(webp|jpg|jpeg|png)$/i;

export async function ogPhoto(path: string): Promise<string | null> {
  if (!VENUE_PATH.test(path)) return null;
  try {
    const file = await readFile(join(process.cwd(), "public", path));
    const jpeg = await sharp(file).resize(500, 680, { fit: "cover" }).jpeg({ quality: 72 }).toBuffer();
    return `data:image/jpeg;base64,${jpeg.toString("base64")}`;
  } catch {
    return null;
  }
}

/** Every usable photo of the list, in order, at most three. */
export async function ogPhotos(paths: readonly string[]): Promise<string[]> {
  const photos = await Promise.all(paths.slice(0, 3).map(ogPhoto));
  return photos.filter((photo): photo is string => photo !== null);
}
