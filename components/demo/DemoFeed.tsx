"use client";

import { useState } from "react";
import FeedPost from "@/components/social/FeedPost";
import { PLACES } from "@/components/demo/demoFixtures";
import type { FeedComment, FeedItem } from "@/lib/social/reactions";

// The friends' feed on sample data: invented posts by the demo's sample
// friends, shown only under /demo's "Sample data" banner. Likes and comments
// work on this screen's state and nothing is saved.
const ME = "demo-me";
const HOUR = 3_600_000;
const person = (id: string, display_name: string) => ({ id, display_name, emoji: null, color: "#7d9bbc" });
const spotOf = (place: (typeof PLACES)[number]) => ({
  id: place.image.match(/[0-9a-f-]{36}/)![0], name: place.name, area: place.area, category: place.key,
  cuisine: "", photo_url: place.image, photo_attribution: null, google_place_id: null,
});
const comment = (id: string, who: ReturnType<typeof person>, body: string, hoursAgo: number): FeedComment => ({
  id, visit_id: "", person_id: who.id, body, created_at: new Date(Date.now() - hoursAgo * HOUR).toISOString(), person: who,
});

const SARA = person("sara", "Sara Ahmed"), ZAIN = person("zain", "Zain Malik"), MAYA = person("maya", "Maya Khan"), OMAR = person("omar", "Omar Ali");

function seed(): FeedItem[] {
  const at = (hoursAgo: number) => new Date(Date.now() - hoursAgo * HOUR).toISOString();
  return [
    { id: "f1", person: ZAIN, spot: spotOf(PLACES[2]), visited_at: at(3), group_label: "Tuesday padel", note: "Won two sets out of three. Court 3 has the best lights.", likes: 4, liked: false,
      comments: [comment("c1", OMAR, "Rematch Thursday?", 2), comment("c2", ZAIN, "Book it.", 1)] },
    { id: "f2", person: SARA, spot: spotOf(PLACES[0]), visited_at: at(26), group_label: "Birthday dinner", note: "The garden table again. Order the mixed grill for the table, not one each.", likes: 7, liked: true,
      comments: [comment("c3", MAYA, "Still thinking about that hummus", 20)] },
    { id: "f3", person: OMAR, spot: spotOf(PLACES[3]), visited_at: at(70), group_label: null, note: "Left at 5, flamingos by 6:30. Bring more water than you think.", likes: 3, liked: false, comments: [] },
    { id: "f4", person: MAYA, spot: spotOf(PLACES[1]), visited_at: at(150), group_label: "Beach day", note: null, likes: 5, liked: false,
      comments: [comment("c4", SARA, "Next time I'm coming", 140)] },
  ];
}

export default function DemoFeed() {
  const [items, setItems] = useState<FeedItem[]>(seed);
  const patch = (id: string, change: (item: FeedItem) => FeedItem) => setItems((rows) => rows.map((row) => (row.id === id ? change(row) : row)));
  const you = person(ME, "You");
  return (
    <div className="grid max-w-[38rem] gap-5">
      {items.map((item) => (
        <FeedPost
          key={item.id}
          item={item}
          me={ME}
          onLike={(liked) => patch(item.id, (row) => ({ ...row, liked, likes: row.likes + (liked ? 1 : -1) }))}
          onComment={async (body) => {
            patch(item.id, (row) => ({ ...row, comments: [...row.comments, { ...comment(`mine-${Date.now()}`, you, body.trim().slice(0, 280), 0), visit_id: item.id }] }));
            return true;
          }}
          onDeleteComment={(gone) => patch(item.id, (row) => ({ ...row, comments: row.comments.filter((c) => c.id !== gone.id) }))}
        />
      ))}
    </div>
  );
}
