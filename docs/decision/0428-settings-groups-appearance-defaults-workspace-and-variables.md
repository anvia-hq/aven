# Settings separates Appearance, groups Workspace overview and Variables, and trims copy

Status: accepted. Supersedes in part 0176 (moves Appearance, Sound, Small models, and Thread auto-compaction out of General, and moves mobile QR pairing from Profile into General). Superseded in part by 0434. Decided 2026-12-13.

## Context

The Settings sidebar grew to 18 items with wide density skew: `General` held six unrelated sections (account, device appearance, sounds, timezone, thread auto-compaction, and small models), while six other pages held a single thin card (`Personal variables`, `Workspace variables`, `GitHub`, `Decision model`, `Webhooks`, `People`). Several pages also had stale or essay-length copy and repeated headings.

## Decision

- Organize Settings into four balanced groups:
  - **Account**: `General` (`/settings/general`: account, timezone, iOS pairing), `Appearance` (`/settings/appearance`: device-local theme, typography, text sizes, sounds), `Profile` (`/settings/profile`: activity and token stats).
  - **Agents**: `Providers` (`/settings/providers`: tabs for `Providers` and `Defaults`, holding small models and thread auto-compaction), `Bots`, `Memory`, `Skills`, `MCP` (`Servers` / `Access tokens`), `Webhooks`.
  - **Workspace**: `Overview` (`/settings/workspace`: GitHub App/account connection + Multiplayer routing), `Members`, `Runtimes`, `Variables` (`/settings/variables`: tabs for `Personal` and `Workspace`).
  - **Platform** (owner-only): `Installation` (`/settings/platform`), `Sandbox` (`/settings/sandbox`), `Accounts` (`/settings/people`), `Announcements` (`/settings/announcements`).
- Keep `beforeLoad` redirect routes at `/settings/environment-variables`, `/settings/workspace-variables`, `/settings/github`, and `/settings/decision-model` so existing bookmarks and tests continue to resolve.
- Shorten verbose page/section descriptions and field labels, remove stale claims (such as boat.dev API keys on Runtimes), and update built-in help skills to match.

## Consequences

- Device-local appearance settings no longer crowd account identity, and agent/model defaults live beside Providers.
- Personal and workspace variables sit side by side as tabs, making their override hierarchy clear.
- Every sidebar link has a distinct accessible label (`Account > General` vs `Workspace > Overview`).
