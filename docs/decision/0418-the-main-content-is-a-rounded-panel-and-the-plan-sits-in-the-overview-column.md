# The main content is a rounded panel and the plan sits in the overview column

Status: accepted. Refines 0052 and 0405 for the shell, and 0054 for where a thread's plan shows. Decided 2026-12-01. Superseded in part by 0423: the rounded frame holds the sidebar as well as the main content, and the sidebar is the page's colour.

## Context

The page filled the window edge to edge, so the sidebar's right border was the only line between the two and a page had no frame of its own. The plan of a working agent was a floating card at the bottom right of the conversation, which sat beside the overview column when that was open instead of in it. A sidebar row's three-dots menu offered only Pin and Archive while the thread's own header had the full set of thread options.

## Decision

- The main content is a rounded panel (`rounded-xl`, an 8px margin on the top, right and bottom, a 1px `border-foreground/8`) on the frame colour. The sidebar's own right border is removed (`group-data-[side=left]:border-r-0` from `app-shell.tsx`, since `packages/ui` is vendored).
- Pages that sized themselves to the window use `--app-height` (`index.css`: `100svh`, less 1rem from 48rem) so they fit inside the margins.
- Aven dark's sidebar and rail (`--chrome`) are `oklch(0.172 0.007 258)` and its page (`--background`) is `oklch(0.229 0.007 248)`, a little lighter than the sidebar, both sampled from reference images the owner chose.
- A thread's plan is a card at the top of the overview column (`overview/components/plan-overview-card.tsx`, built on `OverviewCard`) while the agent works or has an unfinished plan. The floating `PlanCard` stays only where the column is hidden: below `@4xl`, or when the overview panel is closed.
- A sidebar row's menu is `ThreadOptionsMenu`, the same menu as the thread header, with Pin above it and Archive or Restore below it. Manage Sharing opens the sharing dialog from the sidebar and Rename edits the title in the row.
- A thread with a colour draws its mark in that colour at 55% opacity, in the sidebar and in `ThreadMark`, so the idle mark follows the title.
- The proof strip's chips have a subtle border and the empty cells of the activity heatmap use `bg-foreground/8`, since `bg-muted` was nearly the page colour in Aven dark.

## Consequences

- The shell has a visible frame in every theme. A page that sizes itself with a raw `100svh` overflows the panel by 1rem; use `--app-height`.
- Where the overview column is hidden the plan is still the floating card, so two components render a plan.
- Tabs for open threads were tried above and inside the panel and dropped; a thread is still opened from the sidebar one at a time.
