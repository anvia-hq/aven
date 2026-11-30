# Configurable Aven Cloud machine sizes

Status: accepted. Refines 0416. Decided 2026-11-29.

## Context

Previously, `runtimesService.createCloudSandbox` hardcoded every new Aven Cloud computer to `boatMachineType: "default"`, and Fleet's built-in limits gave smaller tiers 10–40 GB disks while operators could neither define multiple machine profiles nor override a project's machine size from the app.

## Decision

1. **Platform-level machine size catalog (`platform_settings` key `cloud_machine_sizes`)**:
   - The platform owner defines one or more named machine sizes (`id`, `label`, `vcpus`, `memoryGb`, `diskGb`) and chooses one `defaultSizeId` via `PUT /platform/cloud/sizes` (or resets to defaults via `DELETE /platform/cloud/sizes`).
   - `GET /platform/cloud/sizes` is readable by any authenticated user so project managers can choose from the sizes the installation offers.
   - Default disk size is **60 GB** (`DEFAULT_SANDBOX_DISK_GB = 60`, `61440` MiB) across all built-in sizes and newly added custom sizes.

2. **Per-project size override (`projects.sandbox_size`)**:
   - Projects default to `sandbox_size = null`, meaning new Aven Cloud threads automatically follow the platform's current `defaultSizeId`.
   - A project manager can override `sandbox_size` in Project > Settings (`PATCH /projects/:id`) with any size currently in the platform catalog, or clear it back to `null` (platform default).
   - If a project's saved `sandbox_size` is later removed from the platform catalog, new sandboxes fall back gracefully to the platform default.

3. **Resource snapshot on `cloud_sandboxes`**:
   - At sandbox creation time, `runtimesService.createCloudSandbox` resolves the project's effective size, maps it to the nearest fixed provider tier (`nearestMachineType`) for `boat`/`lizard`, and persists `size_id`, `vcpus`, `memory_mib`, and `disk_mib` on `cloud_sandboxes`.
   - `runtimesService.cloudRecord` passes the persisted `resources` on `SandboxRecord`, so Fleet creates and forks VMs with exact `vcpus`, `memory_mib`, and `disk_mib` even if the catalog is later edited.

## Consequences

- Existing threads keep the machine size and resources they were created with.
- Fixed-tier providers (`boat`, `lizard`) continue to work without schema enum changes by mapping custom sizes to the closest tier (`small`, `default`, `large`, `xlarge`).
- Fleet uses exact configured CPU, memory, and disk limits for every newly created or forked sandbox.
