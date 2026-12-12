# Repository creation errors explain the failure

Status: accepted. Supersedes the combined taken-name and denied-permission error of [0354](0354-aven-makes-the-repository-a-project-needs.md); its repository creation, authorization and persistence behavior is unchanged. Decided 2026-12-12.

## Context

Creating `indrazm/test` in production failed because that private repository already existed. Aven reported that the name might be taken or that the account might not allow creation. The same message covered every create-time 4xx response, obscuring the difference between a duplicate name, a revoked connection and a permission refusal. Contrary to 0354's assumption, GitHub's structured validation errors can identify a taken name.

## Decision

- Preserve normalized validation fields and rate-limit evidence from failed REST responses in `GithubApiError`. Parse errors defensively; never pass GitHub's raw message, response body or credentials into a user-facing message.
- A repository-name validation error with `already_exists`, or GitHub's `custom` error saying the name already exists on the account, becomes an explicit conflict. The message names the repository and offers Existing or a different name. Only a Repository/name error qualifies; unrelated validation failures do not imply a name collision.
- Distinguish invalid names, other validation failures, rejected credentials and denied access. Each message names a concrete next step. Unrecognized errors use a neutral fallback, not a guessed cause.
- Rate limits, including secondary limits returned as 403, and GitHub outages remain unavailable errors, not repository conflicts. App-token authentication and rate-limit failures are not reported as missing Administration permission.
- A missing Administration grant explains both roles: the app owner enables the permission, then the installation's account owner approves it. An installation can lack the permission because the app never requested it, not just because approval is pending.
- Keep the existing API and toast path. No automatic repository import, extra existence probe, retry, permission bypass or production mutation is added.

## Alternatives considered

- Only rewrite the combined message: rejected because the response would still conflate unrelated causes.
- Probe whether the repository exists before every create: rejected because GitHub already reports collisions, a preflight races with creation, and it adds an external request.
- Display GitHub's raw error text: rejected because external text is untrusted and may contain sensitive values.

## Consequences

A taken name has an actionable answer without guessing about permission or browser state. Missing or malformed error bodies still produce safe fallback messages. Tests own the classification contract at the public GitHub client boundary, including both account types, malformed payloads and non-disclosure; they do not pin error prose. No production deployment or additional live create/delete experiment is part of this change.
