---
name: design-standards
description: "plan-ind's binding visual rules: the owner's five-colour palette, contrast cuts, theme scoping, type, shapes and labels in the Oryvia direction. Use before writing or reviewing any CSS, token, or styled component. Encodes rules the owner has already reversed, so they are not restored by accident."
---

# Design standards

`docs/FRONTEND_DESIGN_STANDARDS.md` is the authority. This is the part that gets
wrong, with the failure each rule prevents.

**Direction (owner, 2026-12-11):** every page follows the Framer template Oryvia's
design system (layout, type rhythm, components, motion), never its content, copy or
images. Sleek and refined, not playful: no tilted cards, no bouncy hovers.

## The palette is five colours

`#7D9BBC` blue, `#F2F2F2` white, `#CE9963` sand, `#9F7652` tan, `#3F230B` brown.
Navy, teal, champagne, the five category-group hues and every earlier palette are
retired. Do not restore them.

## Non-negotiables

1. **Tokens live in `app/styles/tokens.css`, never in a component block.**
   `.home-experience` and `.vote-experience` once each redefined the palette
   locally, so those screens looked right while every other screen rendered a dead
   palette. A hard-coded hex in a rule is the same bug; use the token
   (`--color-block` for dark blocks, `--primary-fill` for the primary button).

2. **Blue and tan never carry text on the light ground.** Blue is 2.6:1 on white,
   tan 3.6:1. Blue is a tint or a fill with brown text; tan is a line. Text in
   those hues uses the deeper shades (`--color-live` `#4A6B8F`, `--color-muted`
   `#6F5139`). State the measured ratio next to any token you change.

3. **One theme: white** (owner, 2026-12-11: "only white", "no dark theme").
   No night palette, no toggle, no `[data-theme]` rules. Don't bring them back.
   Dark blocks (footer, funnel, how-it-works) use `--color-block`.

4. **Primary is brown with white text** (`--primary-fill`/`--primary-ink`).

4a. **Moving parts earn attention** (owner, after the Reachwise template): the
   landing shows the product working (toasts, the deal funnel, the radar).
   Loops run only on screen and stand still under reduced motion.

5. **Shapes**: pill for buttons and chips, 12px for fields and thumbs, 18px for
   cards, panels and photo frames. Avatars round.

6. **Type**: system font; headings 500 with tight tracking; nothing above 600; one
   Instrument Serif italic `.accent` phrase per heading.

7. **Labels**: one `.eyebrow` above a page or section head (mono, uppercase, pill,
   sand dot). It is the only uppercase in the UI; never two stacked, never card
   decoration.

8. **Define nothing you do not render.** Add a colour and apply it in the same
   change.

9. **Colour is never the only signal.** Pair every coloured element with text or
   shape (`aria-pressed`, a label, a check).

10. **Focus rings stay ink and inset** (`outline: 2px solid currentColor;
    outline-offset: -2px`). Inline prose links are the only exception.

11. **No green glowing dots, no pulsing status lights.**

## People

Most participants have no account and no photo. An avatar is **initials on a fill
from the palette, picked by the name** (`lib/avatar.ts`), each pair at least 4.5:1.
Never a stock photo or a generated face: that fabricates an identity. Show faces
wherever the data exists; "who" is why a group looks at the screen together.
