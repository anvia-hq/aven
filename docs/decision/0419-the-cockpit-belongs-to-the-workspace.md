# The cockpit belongs to the workspace

Status: accepted. Supersedes 0104's rule that the cockpit is the person's own, and refines 0109's rule on whose cockpit an agent works. Decided 2026-12-04.

## Context

Decision 0104 made the cockpit (inbox, tasks, notes, tags) the person's, in every workspace, as their bots and skills are. A shared workspace could not hold shared tasks: work a team captures together stayed in each member's own cockpit, invisible to the others.

## Decision

- **The cockpit is the workspace's.** `cockpit_inbox_items`, `cockpit_tasks`, `cockpit_notes` and `cockpit_tags` hold an `organization_id` instead of a `user_id`, and every route scopes to the session's active workspace (`modules/cockpit`, `org` on the router). A workspace member works the same cockpit as the rest, with a task's numbering, the item cap and the tag pool per workspace. A person switching workspaces sees that workspace's cockpit.
- **Each person's records move to their personal workspace.** The migration backfills `organization_id` from `personal-<user id>`, the workspace `ensurePersonalOrganization` gives every person, creating any that are missing, so nothing is lost; a shared workspace starts with an empty cockpit.
- **A thread's agent reads the thread's workspace cockpit** (`threads/messages.ts`, unchanged access rules: read only), and **a bot works its owner's personal workspace** (`bot.cockpit`, the `<current-work>` snapshot and the activity digest alike). A bot is a person's (decisions 0058 and 0060) and has no workspace of its own; what a bot sees and writes stays what its owner sees alone.
- The wire does not change: `cockpit` on `run.start`, `run.resume` and `bot.reply` still says `read` or `write`, and the control plane still answers `cockpit.read` and `bot.cockpit` by building the caller server-side.

## Consequences

- A workspace's cockpit is shared by all its members, with no per-member view of it.
- A bot's cockpit and the cockpit its person sees in the app are the same only when the person is in their personal workspace; what a bot files while the person works elsewhere appears in the personal one.
- The cockpit's limits (`COCKPIT_ITEMS_MAX`, `TAGS_DEFINED_MAX`) now apply per workspace.
