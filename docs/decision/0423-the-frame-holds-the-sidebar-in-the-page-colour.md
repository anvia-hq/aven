# The frame holds the sidebar in the page colour

Status: accepted. Supersedes in part 0405 (the sidebar no longer shares the rail's surface) and 0418 (the rounded panel no longer holds only the main content, Aven dark's sidebar is no longer `--chrome`, and its page and rail are darker and neutral) and 0372 (Aven dark's inline code is warm). Decided 2026-12-12.

## Context

0418 made the main content a rounded panel and left the sidebar outside it, painted with `--chrome` like the rail (0405). The frame therefore drew a line between the thread list and the page it opens, and the sidebar read as part of the window around the app rather than part of the app.

## Decision

- One rounded frame holds both the sidebar and the main content. Only the narrow rail stays outside it.
- The sidebar container sits 8px from the top and bottom (`inset-y-2 h-auto`), with rounded left corners and a 1px `border-foreground/8` on its top, left and bottom. Its inner surface is rounded to match (`*:rounded-l-xl`). The main content keeps the same margins, rounds only its right corners and keeps its left border, which divides the sidebar from the page. These classes live in `app-shell.tsx`, because `packages/ui` is vendored.
- The sidebar is the page's colour in every theme. The shell no longer overrides `--sidebar` and `--sidebar-accent` with `--chrome` and `--chrome-accent`, so each palette's own `--sidebar: var(--background)` and `--sidebar-accent` apply (as 0266 first asked).
- Aven dark's page (`--background`) goes from 0418's `oklch(0.229 0.007 248)` to `oklch(0.205 0.002 280)`, and its rail (`--chrome`) from `oklch(0.172 0.007 258)` to `oklch(0.172 0.002 280)`. Now that the sidebar carries the page colour, the owner wanted it a little darker, and both surfaces neutral: chroma 0.002, the same as Aven light, in place of the blue tint. The page stays lighter than the rail.
- Aven dark's inline code colour (`--code`) goes from 0372's gray to a lighter warm sand, `oklch(0.86 0.05 65)`, so code spans stand out from the neutral page. Its 7% background follows it, and so do the mention chips that use `text-code`. Aven light keeps 0372's gray.
- The rail, and the shell behind the frame, keep `--chrome`.
- The sidebar header's top padding goes from 14px to 8px, so its search row stays close to where it was now that the frame starts 9px down.

## Consequences

- The sidebar and the page read as one surface inside one frame, separated by a hairline, in every theme and mode.
- The rail is now the only `--chrome` column, so a theme's frame colour shows as the rail and the margin around the frame.
- Hover and active rows in the sidebar use the palette's `--sidebar-accent`, which each palette tuned against its page colour.
