import { UnavailableError } from "@aven/server-kit/errors";

import {
  FLEET_BOOT_COMMAND,
  FLEET_BOOT_TIMEOUT_MS,
  FLEET_FRESH_JOURNAL_COMMAND,
  fleetBootEnv,
} from "./boot";
import { FleetApiError, type FleetClient } from "./client";
import { fleetAutoStopSeconds } from "./config";
import type { FleetSandbox, FleetWake } from "./types";
import type { SandboxClock } from "../types";

const READY = new Set(["running"]);

const WAITING = new Set(["creating", "starting", "stopping", "snapshotting"]);

const GONE_STATES = new Set(["destroyed", "failed"]);

const realClock: SandboxClock = {
  now: () => Date.now(),
  sleep: (ms) => Bun.sleep(ms),
};

const gone = (error: unknown) => error instanceof FleetApiError && error.status === 404;

export async function wakeFleetSandbox(input: FleetWake) {
  const clock = input.clock ?? realClock;
  const ttlSeconds = input.autoStopSeconds ?? fleetAutoStopSeconds();
  const { sandboxId, started } = await ensureSandbox(
    input,
    clock,
    input.readyTimeoutMs ?? 75_000,
    ttlSeconds,
  );

  if (started) input.forget?.();

  const settleMs = input.settleMs ?? (started ? 0 : 10_000);

  if (await waitFor(input.connected, clock, clock.now() + settleMs)) return { started };

  const { apiKey, runnerToken } = input.record;

  try {
    await input.client.exec(apiKey, sandboxId, FLEET_BOOT_COMMAND, {
      env: fleetBootEnv(input.runnerUrl, runnerToken, input.release),
      timeoutMs: FLEET_BOOT_TIMEOUT_MS,
    });
  } catch (error) {
    throw asUnavailable(error);
  }

  if (await waitFor(input.connected, clock, clock.now() + (input.connectTimeoutMs ?? 180_000)))
    return { started };

  throw new UnavailableError(
    `The Fleet sandbox ${sandboxId} did not connect. It has to reach ${input.runnerUrl}`,
  );
}

async function ensureSandbox(
  input: FleetWake,
  clock: SandboxClock,
  readyTimeoutMs: number,
  ttlSeconds: number,
) {
  const { record, client } = input;

  if (record.sandboxId) {
    const existing = await prepare(
      client,
      record.apiKey,
      record.sandboxId,
      clock,
      readyTimeoutMs,
      ttlSeconds,
    );

    if (existing) return { sandboxId: existing.id, started: existing.resumed };
  }

  let created: FleetSandbox;
  let environment = record.environment;

  const createFresh = () =>
    client.createSandbox(record.apiKey, {
      machineType: record.machineType,
      resources: record.resources,
      image: input.image,
      ttlSeconds,
    });

  if (environment) {
    try {
      created = await client.forkSnapshot(record.apiKey, environment, {
        machineType: record.machineType,
        resources: record.resources,
        ttlSeconds,
      });
    } catch (error) {
      if (!gone(error)) throw asUnavailable(error);

      environment = null;

      try {
        created = await createFresh();
      } catch (fallback) {
        throw asUnavailable(fallback);
      }
    }
  } else {
    try {
      created = await createFresh();
    } catch (error) {
      throw asUnavailable(error);
    }
  }

  await input.saveSandboxId(created.id);
  const ready = await prepare(client, record.apiKey, created.id, clock, readyTimeoutMs, ttlSeconds);

  if (!ready) throw new UnavailableError("Fleet did not keep the sandbox it created");

  try {
    await client.extend(record.apiKey, ready.id, ttlSeconds);
  } catch (error) {
    throw asUnavailable(error);
  }

  if (environment) {
    try {
      await client.exec(record.apiKey, ready.id, FLEET_FRESH_JOURNAL_COMMAND);
    } catch (error) {
      await client.destroy(record.apiKey, ready.id).catch(() => undefined);
      throw asUnavailable(error);
    }
  }

  return { sandboxId: ready.id, started: true };
}

async function prepare(
  client: FleetClient,
  apiKey: string,
  sandboxId: string,
  clock: SandboxClock,
  readyTimeoutMs: number,
  ttlSeconds: number,
) {
  let sandbox: FleetSandbox;

  try {
    sandbox = await watch(client, apiKey, sandboxId, clock, readyTimeoutMs);
  } catch (error) {
    if (gone(error)) return undefined;

    throw asUnavailable(error);
  }

  if (GONE_STATES.has(sandbox.state)) return undefined;

  const resumed = sandbox.state === "stopped";

  if (resumed) {
    try {
      await client.start(apiKey, sandboxId);
      sandbox = await watch(client, apiKey, sandboxId, clock, readyTimeoutMs);
    } catch (error) {
      if (gone(error)) return undefined;

      throw asUnavailable(error);
    }

    if (GONE_STATES.has(sandbox.state)) return undefined;

    if (!READY.has(sandbox.state))
      throw new UnavailableError(
        sandbox.state
          ? `The Fleet sandbox is ${sandbox.state}`
          : "The Fleet sandbox did not become ready",
      );

    try {
      await client.extend(apiKey, sandboxId, ttlSeconds);
    } catch (error) {
      if (gone(error)) return undefined;

      throw asUnavailable(error);
    }
  }

  if (!READY.has(sandbox.state))
    throw new UnavailableError(
      sandbox.state
        ? `The Fleet sandbox is ${sandbox.state}`
        : "The Fleet sandbox did not become ready",
    );

  return { id: sandbox.id, resumed };
}

async function watch(
  client: FleetClient,
  apiKey: string,
  sandboxId: string,
  clock: SandboxClock,
  readyTimeoutMs: number,
) {
  const deadline = clock.now() + readyTimeoutMs;
  let sandbox = await client.getSandbox(apiKey, sandboxId);

  for (let i = 0; i < 100 && WAITING.has(sandbox.state); i++) {
    if (clock.now() >= deadline) break;

    await clock.sleep(1_000);
    sandbox = await client.getSandbox(apiKey, sandboxId);
  }

  if (WAITING.has(sandbox.state))
    throw new UnavailableError(`The Fleet sandbox is still ${sandbox.state}`);

  return sandbox;
}

async function waitFor(connected: () => boolean, clock: SandboxClock, deadline: number) {
  for (let i = 0; i < 400; i++) {
    if (connected()) return true;

    if (clock.now() >= deadline) return false;

    await clock.sleep(1_000);
  }

  return connected();
}

function asUnavailable(error: unknown) {
  if (error instanceof UnavailableError) return error;

  if (error instanceof FleetApiError) return new UnavailableError(error.message);

  return new UnavailableError("Could not reach the Fleet server");
}
