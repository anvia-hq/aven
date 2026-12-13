# Settings extracts Model defaults, adds thread branch prefix, and simplifies Providers, Memory, and compaction

Status: accepted. Supersedes in part 0428 (extracts `Settings > Model` from `Settings > Providers`, moves default model and reasoning effort selection out of provider rows, adds thread branch prefix to `Settings > General`, removes manual `+ Add note` creation from `Settings > Memory`, and removes per-project compaction overrides). Decided 2026-12-13.

## Context

`Settings > Providers` mixed two responsibilities: connecting credentials/endpoints and choosing which model runs by default (via per-provider `Model` fields, `Default` badges, `Make default` buttons, and a `Defaults` tab). Meanwhile, users needed a way to set a default reasoning effort alongside their default model, customize the branch prefix for newly created threads (`aven/<id>` by default), and avoid confusing per-project auto-compaction overrides or manual memory note creation forms that overlapped with agent-authored memory.

## Decision

- **Extract `Settings > Model` (`/settings/model`)** right below `Settings > Providers` in the Agents group, holding **Default model** (model picker + **Reasoning effort** slider saved on `providers.reasoning_effort` and inherited by new threads, bots, and hosted runs unless overridden), **Small models**, and **Thread auto-compaction**. Redirect `/settings/providers?tab=defaults` to `/settings/model`.
- **Keep `Settings > Providers` strictly for credentials, endpoints, and custom models**: remove per-provider model dropdowns, `Default` badges, and `Make default` controls from provider rows/panels, and make `providers.model_id` nullable for all provider kinds (refusing base-URL providers at run time with a clear message pointing to `Settings > Model` if no model was chosen).
- **Remove per-project auto-compaction overrides**: remove `Project > Settings > About`'s compaction selector and `PATCH /projects/:id` compaction inputs so `effectiveCompactAfterTokens` resolves solely from the person's setting in `Settings > Model` (existing `projects` columns remain unused for compatibility). Show the active custom compaction threshold in a native thread's `EnvironmentCard` with a warning icon and tooltip below 256,000 tokens.
- **Customizable thread branch prefix (`Settings > General`)**: add `user_settings.branch_prefix` and `threads.branch_prefix` (`PUT /preferences/branch-prefix`). Validate prefixes against git ref rules (`@aven/protocol/thread-branch`), snapshot the person's prefix onto each newly created thread so changing the setting only affects future threads, and support multi-segment prefixes in `threadBranchFamily`, `ship`, and `pull-request`.
- **Remove manual `+ Add note` from `Settings > Memory`**: agents author memory notes; users inspect, edit, rename, delete, and review History in `Settings > Memory` (the backend `POST /memory` endpoint remains for API/native clients).
- **Redesign `Settings > Sandbox` Machine sizes** as a unified expandable list matching `ProvidersList`, and remove CSS scroll-snap from the Theme palette rail so trackpad scrolling stays smooth.

## Consequences

- Provider setup is focused on authentication and endpoints; all model behavior (default model, default reasoning effort, small models, auto-compaction) lives on one screen (`Settings > Model`).
- Existing threads keep their original `aven/<id>` branch names while new threads adopt the user's configured prefix.
- Auto-compaction behavior is predictable from one user-level control rather than hidden project overrides.
