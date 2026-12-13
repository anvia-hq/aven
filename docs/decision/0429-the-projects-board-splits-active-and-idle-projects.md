# The projects board splits active and idle projects

Status: accepted. Supersedes 0424 and supersedes in part 0275 (the single uniform-height grid, empty-card placeholder and card footer). Decided 2026-12-13.

## Context

0424 gave every project card the same height (`min-h-56`) with a centered "No threads yet" placeholder and a footer row repeating `Any computer`. In a workspace with one or two active repositories and a dozen idle ones, most of the viewport became empty dark boxes, making the active threads harder to scan.

## Decision

- `projects-board.tsx` splits entries into two sections when both exist: **Active** projects (those with threads) in a 1/2/3-column grid, and compact **Projects** (idle projects with no threads) in a 1/2/3/4-column directory grid.
- An active card renders a compact header (project tile, name, an inline `{n} running` pill when threads are working, inline source/branch/runner metadata, and a `+` new-thread button) above an inner thread list showing up to 4 threads (or 50 on Archived) and an `n more thread(s)` row when truncated.
- An idle card renders a single compact row with the project tile, name, inline metadata, and `+` button — no empty placeholder box.
- `RunnerStatus` renders only for projects pinned to a specific runner (`runtimeId !== null`); `Any computer` is omitted from card metadata to reduce repetition.
- The `ProjectMenu` repository and folder pickers shorten matching owner/repo names via `projectDetail`/`repositoryDetail` (`place.ts`) so the repo name is not repeated beside the label.

## Consequences

- Active threads occupy the top of `/projects`, while idle projects scan as a dense directory below.
- Open vs. Archived remains transient (`useState("open")`) so reloading `/projects` still returns to Open (0275).
