# Fleet is a sandbox provider

Status: accepted. Adds to 0307 (a provider is its own folder in `@aven/sandbox`), 0392 (capabilities, credentials, the reconciler) and 0415 (removal of Spaces). Decided 2026-11-29.

## Context

Self-hosted Aven installations need a sandbox provider that runs microVMs on hardware the operator owns, without a third-party SaaS dependency. Fleet (`fleet-server`, `v0.1.2+`) runs libkrun or Firecracker microVMs behind a small HTTP API (`/v1/sandboxes`, `/v1/snapshots`) with bearer-token auth, `X-Fleet-Owner` isolation, opt-in unrestricted egress through a host-mediated proxy (`--allow-unrestricted-egress`, `--allow-egress-cidr`), `POST /v1/sandboxes/{id}/start` restart preserving the writable rootfs, `PATCH /v1/sandboxes/{id}` lease updates (including `idle_timeout_ms: null` to disable Fleet's own idle reaper), and independent CoW disk snapshots that can be forked with unrestricted egress and deleted without breaking forks.

Because Fleet guests have no direct network interface and route all outbound connections through the guest proxy bridge (`HTTP_PROXY`/`HTTPS_PROXY=http://127.0.0.1:18080`), Bun's `new WebSocket(url, init)` inside `aven runner run` must also pass an explicit `proxy` option from `HTTPS_PROXY`/`HTTP_PROXY` (honoring `NO_PROXY`), since Bun does not read proxy environment variables automatically for WebSockets.

## Decision

- `sandbox/src/fleet/` is a `CloudProviderModule` (`kind: "fleet"`) with its own client, config, boot script, wake flow, stop/destroy helpers, lifetime tracker, and `module.ts`.
- `"fleet"` joins `SANDBOX_PROVIDERS` and `RUNTIME_PROVIDERS`, using the template runtime ID `00000000-0000-4000-8000-000000000006` (never reusing the retired Spaces ID `0003`).
- Settings > Sandbox requires both the Fleet server address and bearer API token (`FLEET_API_TOKEN`); the address a sandbox dials is optional and may be a private or tailnet address permitted via Fleet's `--allow-egress-cidr`.
- Sandboxes are created and forked with `egress: { mode: "unrestricted" }` (never carrying Fleet-vault secrets), resource limits mapped from `BoatMachineType`, and `X-Fleet-Owner` defaulting to `aven` (overridable with `AVEN_FLEET_OWNER`).
- After creation or start, `extend` sends `PATCH /v1/sandboxes/{id}` with `ttl_ms`, `idle_timeout_ms: null`, and `touch: true` so Aven's lifecycle reconciler owns idle stopping while Fleet's TTL acts as the safety backstop.
- Boot passes `AVEN_URL`, `AVEN_RUNTIME_TOKEN`, `AVEN_DIRS=/workspace`, and optional `AVEN_RELEASE` via `POST /v1/sandboxes/{id}/exec` `env` (never written to disk) and launches `setsid nohup aven runner run` in the background; `exec` decodes Fleet's byte-array `stdout`/`stderr`.
- Saved environments map to Fleet disk-only snapshots (`POST /v1/sandboxes/{id}/snapshots` with `include_memory: false`), returning Fleet's generated snapshot ID so re-saving replaces the previous snapshot atomically.
- `packages/runtime-client/src/runner.ts` resolves `HTTPS_PROXY`/`HTTP_PROXY` (respecting `NO_PROXY`) via `packages/runtime-client/src/proxy.ts` and passes `proxy` to `new WebSocket(...)`.

## Consequences

- Self-hosted operators can run Aven Cloud sandboxes on their own Fleet server with native stop/start, lease extension, and project environment snapshots.
- Operators running Fleet for Aven must start `fleet-server` with `--allow-unrestricted-egress`, an Ubuntu/Debian `--default-image` (glibc, since `aven` is a glibc binary) pulled or `--auto-pull-images`, and `--allow-egress-cidr` when the control plane is on a private or tailnet address.
- `aven` runners behind any corporate or sandbox HTTP/HTTPS proxy can now connect their WebSocket out to the control plane automatically.
