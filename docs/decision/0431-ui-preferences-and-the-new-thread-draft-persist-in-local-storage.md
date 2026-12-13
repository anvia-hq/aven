# UI preferences and the new-thread draft persist in localStorage

Status: accepted. Supersedes in part 0208 (new threads start from the persisted overview default), 0209 and 0341 (the new-thread composer saves its draft and files), and 0370 (markdown and SVG source-mode toggles persist). Decided 2026-12-13.

## Context

Several high-frequency UI preferences (sidebar open state, Git Center tab/view/PR tab/sign-off/pull bucket, Cockpit tasks view, file viewer rendered/source toggle, new threads' overview panel default, and project tracked-item filter) reset on every reload, and navigating away from `/threads` discarded an unsent first prompt and its attached files. Meanwhile, route-level code splitting meant module-level `registerUserState` calls inside unvisited routes did not run on sign-out.

## Decision

- **Device UI preferences persist in `localStorage` with runtime validation** so corrupted or unexpected values fall back safely: `aven.sidebar-open`, `aven.diff-layout` (shared with Git Center), `aven.git-center.pr-tab`, `aven.git-center.signoff`, `aven.git-center.pull-bucket`, `aven.cockpit.tasks-view`, `aven.file-viewer.markdown-source`, `aven.file-viewer.svg-source`, `aven.overview.default-open`, and `aven.projects.tracked-filter`.
- **New-thread composer drafts persist** under `aven.thread.new.draft` (`NEW_THREAD_DRAFT_ID = "new"`) with attached files in IndexedDB `aven.drafts`, matching existing thread drafts (0209, 0341). Creating a thread clears the draft record and awaits `forgetDraftFiles("new")` before navigating; failure to start keeps the draft intact.
- **Per-thread state** (`aven.git-center.views`, `aven.thread.<id>.ended-tasks-open`) stays scoped to its project or thread, preserving 0182's auto-open rule for ended tasks when nothing is running.
- **Central sign-out hygiene:** `clearUserState()` in `lib/user-state.ts` unconditionally removes all user-scoped storage keys and prefixes (including `aven.git-center.views`, `aven.new-thread.project`, `aven.new-thread.runtime`, `aven.secret-scope`, `aven.runtimes.updating`, `aven.thread.*`, and `aven.files.*`), and `useSignOut()` clears IndexedDB draft files regardless of which lazy route chunks were loaded.
- **Contextual tooltips:** A single `<TooltipProvider delay={300}>` lives in `routes/__root.tsx`, and `ActionTooltip` (`components/action-tooltip.tsx`) provides styled Base UI tooltips with keyboard shortcut badges across icon controls and status indicators.

## Consequences

- Returning users keep their layout, diff, viewer, and composer choices across reloads without leaking account-scoped IDs or drafts across sign-out.
- Because `aven.file-viewer.*` and `aven.overview.default-open` sit outside the `aven.files.` and `aven.thread.` prefixes, UI preferences survive sign-out while account-bound thread and explorer records are wiped.
