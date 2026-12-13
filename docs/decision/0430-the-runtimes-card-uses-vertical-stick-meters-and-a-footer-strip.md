# The runtimes card uses vertical stick meters and a footer strip

Status: accepted. Supersedes 0363 (thin circular metric rings and single-row header badges). Decided 2026-12-13.

## Context

0363 placed circular rings beside each load percentage and crowded `This computer`, `GitHub: this machine`, `Update available`, `Online`, and action icons onto one header row. On typical desktop widths the header wrapped or truncated the runtime version/seen metadata, and the thin 28px rings read less clearly at a glance than a linear segmented gauge.

## Decision

- `runtimes-list.tsx` lays out each runtime card in three bands: a clean header (icon, name + inline status dot, `Built in` badge if built-in, version/last-seen/sandbox metadata, and action buttons), a 3-column load band (`CPU`, `MEM`, `DSK`), and a bottom footer strip (`bg-muted/20`) carrying `This computer`, `GitHub: …`, and `vX.Y.Z available` when an update exists.
- `metric-sticks.tsx` replaces `metric-ring.tsx`: each load column (`role="meter"`) displays its label, `text-lg` percentage, and capacity detail above a full-width row of 24 segmented vertical sticks (`MetricSticks`) coloured by `meterLevel`.
- `update-rail-button.tsx` groups pending server and runner updates into compact rows with version transitions (`from → to`), inline `Update` / `Update now` triggers, and a `Manage computers` link.

## Consequences

- Header metadata no longer competes with origin/GitHub/update badges, and resource pressure reads linearly across CPU, MEM, and DSK.
- `metric-ring.tsx` and its unit test are removed in favor of `metric-sticks.tsx` and `metric-sticks.test.ts`.
