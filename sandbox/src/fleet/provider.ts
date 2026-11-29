import { UnavailableError } from "@aven/server-kit/errors";

import { RuntimeOfflineError } from "../offline";
import { FleetClient } from "./client";
import {
  fleetApiBase,
  fleetApiKey,
  fleetAutoStopSeconds,
  fleetImage,
  fleetRelease,
  fleetRunnerUrl,
} from "./config";
import { fleetLifetime } from "./lifetime";
import { destroyFleetSandbox, stopFleetSandbox } from "./stop";
import { wakeFleetSandbox } from "./wake";
import type { SandboxRunner, ThreadPlace } from "../types";
import type { FleetProvider, FleetProviderDeps } from "./types";

const RELEASE_TIMEOUT_MS = 30_000;

const inflight = new Map<string, Promise<unknown>>();

function defaultClient() {
  return new FleetClient(fetch, fleetApiBase());
}

export function createFleetProvider<T extends SandboxRunner>(
  deps: FleetProviderDeps<T>,
): FleetProvider<T> {
  const clientOf = deps.client ?? defaultClient;
  const runnerUrl = deps.runnerUrl ?? fleetRunnerUrl;
  const image = deps.image ?? fleetImage;
  const release = deps.release ?? fleetRelease;

  async function wake(runtimeId: string, offline?: string) {
    const record = await deps.record({ runtimeId });

    if (!record) throw new RuntimeOfflineError(offline);

    const resolvedBase = record.credentials?.base
      ? fleetApiBase(record.credentials.base)
      : undefined;
    const client = resolvedBase ? new FleetClient(fetch, resolvedBase) : clientOf();
    const resolvedRunnerUrl = record.credentials?.runnerUrl
      ? fleetRunnerUrl(undefined, record.credentials.runnerUrl)
      : runnerUrl();
    const autoStopSeconds = fleetAutoStopSeconds();
    const { started } = await wakeFleetSandbox({
      record,
      client,
      runnerUrl: resolvedRunnerUrl,
      image: image(),
      release: release(),
      autoStopSeconds,
      saveSandboxId: (sandboxId) => deps.saveSandboxId(runtimeId, sandboxId),
      connected: () => deps.hub.get(runtimeId) !== undefined,
      forget: () => deps.hub.disconnect?.(runtimeId, "The computer was stopped and started again"),
      clock: deps.clock,
    });
    fleetLifetime.woke(runtimeId, started, autoStopSeconds * 1000);
    const connection = deps.hub.get(runtimeId);

    if (!connection) throw new RuntimeOfflineError(offline);

    return connection;
  }

  return {
    kind: "fleet",
    start(place, offline) {
      const running = inflight.get(place.runtimeId);

      if (running) return running as Promise<T>;

      const waking = wake(place.runtimeId, offline).finally(() => {
        if (inflight.get(place.runtimeId) === waking) inflight.delete(place.runtimeId);
      });
      inflight.set(place.runtimeId, waking);
      return waking;
    },
    async release(place: ThreadPlace, runner: T | undefined) {
      if (!runner) return;

      await runner.call("sandbox.release", { threadId: place.threadId }, RELEASE_TIMEOUT_MS);
    },
    async stop(runtimeId) {
      const record = await deps.record({ runtimeId, revoked: true });

      if (!record || !record.sandboxId) return;

      const resolvedBase = record.credentials?.base
        ? fleetApiBase(record.credentials.base)
        : undefined;
      const client = resolvedBase ? new FleetClient(fetch, resolvedBase) : clientOf();
      await stopFleetSandbox(record, client);
    },
    async destroy(sandboxId) {
      const apiKey = (deps.apiKey ?? fleetApiKey)();

      if (!apiKey) throw new UnavailableError("The Fleet API token is not set");

      await destroyFleetSandbox(apiKey, sandboxId, clientOf());
    },
  };
}
