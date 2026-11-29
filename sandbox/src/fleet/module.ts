import { UnavailableError } from "@aven/server-kit/errors";

import { FleetApiError, FleetClient } from "./client";
import { fleetApiBase, fleetApiKey, fleetAutoStopSeconds, fleetConfigured } from "./config";
import { fleetLifetime } from "./lifetime";
import { createFleetProvider } from "./provider";
import { destroyFleetSandbox, stopFleetSandbox } from "./stop";
import type {
  CloudProviderModule,
  ProviderCapabilities,
  ProviderCredentials,
  ProviderDeps,
  SandboxRunner,
} from "../types";

const CAPABILITIES: ProviderCapabilities = {
  stopMode: "native_resume",
  supportsMaxLifetime: true,
  supportsDiskSizeQuery: false,
  defaultAutoStopSeconds: fleetAutoStopSeconds(),
};

function resolvedBase(credentials?: ProviderCredentials) {
  try {
    return credentials ? fleetApiBase(credentials.base) : fleetApiBase();
  } catch {
    return null;
  }
}

function clientFor(credentials?: ProviderCredentials) {
  return credentials
    ? new FleetClient(fetch, fleetApiBase(credentials.base))
    : new FleetClient(fetch, fleetApiBase());
}

function key(credentials?: ProviderCredentials) {
  const apiKey = credentials?.apiKey.trim() || fleetApiKey();

  if (!apiKey) throw new UnavailableError("The Fleet API token is not set");

  return apiKey;
}

const gone = (error: unknown) => error instanceof FleetApiError && error.status === 404;

export const fleetModule: CloudProviderModule = {
  capabilities: CAPABILITIES,
  apiKey: fleetApiKey,
  ready: fleetConfigured,
  create: <T extends SandboxRunner>(deps: ProviderDeps<T>) =>
    createFleetProvider<T>({
      hub: deps.hub,
      record: deps.record,
      saveSandboxId: deps.saveSandboxId,
      clock: deps.clock,
    }),
  stop: async (record, credentials) => {
    if (!record.sandboxId) {
      fleetLifetime.stopped(record.runtimeId);
      return;
    }

    const resolved = credentials ?? record.credentials;
    const effective = resolved ? { ...record, apiKey: resolved.apiKey } : record;
    await stopFleetSandbox(effective, clientFor(resolved));
    fleetLifetime.stopped(record.runtimeId);
  },
  extend: async (record, options, credentials) => {
    if (!record.sandboxId) return;

    const resolved = credentials ?? record.credentials;
    const apiKey = resolved?.apiKey ?? record.apiKey;
    await clientFor(resolved).extend(apiKey, record.sandboxId, options?.ttlSeconds);
  },
  probeSandbox: async (sandboxId, credentials) => {
    const apiKey = credentials?.apiKey.trim() || fleetApiKey();
    const base = resolvedBase(credentials);

    if (!apiKey || !base) return "unknown";

    try {
      const sandbox = await new FleetClient(fetch, base).getSandbox(apiKey, sandboxId);

      if (sandbox.state === "destroyed" || sandbox.state === "failed") return "absent";

      if (sandbox.state === "stopped" || sandbox.state === "stopping") return "stopped";

      return "running";
    } catch (error) {
      if (gone(error)) return "absent";

      return "unknown";
    }
  },
  removeSandbox: async (sandboxId, credentials) => {
    const apiKey = credentials?.apiKey.trim() || fleetApiKey();
    const base = resolvedBase(credentials);

    if (!apiKey || !base) return false;

    await destroyFleetSandbox(apiKey, sandboxId, new FleetClient(fetch, base));
    return true;
  },
  saveEnvironment: async (sandboxId, _name, credentials) =>
    clientFor(credentials).saveSnapshot(key(credentials), sandboxId),
  readEnvironment: async (name, credentials) => {
    const apiKey = credentials?.apiKey.trim() || fleetApiKey();
    const base = resolvedBase(credentials);

    if (!apiKey || !base) return null;

    return new FleetClient(fetch, base)
      .getSnapshot(apiKey, name)
      .catch((error: unknown) => (gone(error) ? null : Promise.reject(error)));
  },
  removeEnvironment: async (name, credentials) => {
    const apiKey = credentials?.apiKey.trim() || fleetApiKey();
    const base = resolvedBase(credentials);

    if (!apiKey || !base) return false;

    try {
      await new FleetClient(fetch, base).deleteSnapshot(apiKey, name);
      return true;
    } catch (error) {
      if (gone(error)) return true;

      throw error;
    }
  },
  lifetime: fleetLifetime,
};
