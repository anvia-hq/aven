# Remove the Spaces sandbox provider

Status: accepted. Supersedes 0306. Decided 2026-11-29.

## Context

Spaces (decision 0306) is being sunsetted as a standalone sandbox server, and maintaining a dedicated Spaces client, boot script, wake flow, and Settings > Sandbox form branch adds dead surface across `@aven/protocol`, `@aven/sandbox`, `apps/control-plane`, and `apps/platform`.

Aven's remaining cloud providers (`boat`, `lizard`, and `sprites`) share no code with Spaces beyond the small `isRelease` helper that `lizard` and `sprites` had imported from `sandbox/src/spaces/boot.ts`.

## Decision

- Extract `isRelease` into `sandbox/src/release.ts` for shared use across sandbox providers.
- Delete `sandbox/src/spaces/` and remove `"spaces"` from `SANDBOX_PROVIDERS`, `RUNTIME_PROVIDERS`, `SandboxProviderName`, `CLOUD_PROVIDERS`, `sandboxProvider`, `cloudSettingsService`, and Settings > Sandbox.
- Do not reuse the retired template runtime ID `00000000-0000-4000-8000-000000000003` (`SPACES_RUNTIME_ID`); future providers take the next unused ID in `sandbox/src/cloud-id.ts`.

## Consequences

- Installations now choose among `boat`, `lizard`, and `sprites` in Settings > Sandbox, with no Spaces-specific mandatory server-address branch.
- Existing historical database rows referencing `provider = "spaces"` remain readable in Postgres (the column is text, not a Postgres enum), while Aven no longer offers or wakes Spaces sandboxes.
