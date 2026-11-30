import { DEFAULT_SANDBOX_DISK_GB } from "@aven/protocol/runtimes";
import type { SandboxResources } from "@aven/protocol/types";
import { UnavailableError } from "@aven/server-kit/errors";

import { isRelease } from "../release";
import { sandboxSettingsOf } from "../settings";
import type { FleetMachineType, FleetResourceLimits } from "./types";

const AUTO_STOP_SECONDS = 2 * 60 * 60;

const DEFAULT_OWNER = "aven";

const DEFAULT_EXEC_TIMEOUT_MS = 300_000;

const DEFAULT_DISK_MIB = DEFAULT_SANDBOX_DISK_GB * 1024;

const LIMITS_MAP: Record<FleetMachineType, FleetResourceLimits> = {
  small: {
    vcpus: 2,
    memory_mib: 2048,
    disk_mib: DEFAULT_DISK_MIB,
    default_exec_timeout_ms: DEFAULT_EXEC_TIMEOUT_MS,
  },
  default: {
    vcpus: 4,
    memory_mib: 4096,
    disk_mib: DEFAULT_DISK_MIB,
    default_exec_timeout_ms: DEFAULT_EXEC_TIMEOUT_MS,
  },
  large: {
    vcpus: 4,
    memory_mib: 8192,
    disk_mib: DEFAULT_DISK_MIB,
    default_exec_timeout_ms: DEFAULT_EXEC_TIMEOUT_MS,
  },
  xlarge: {
    vcpus: 8,
    memory_mib: 16384,
    disk_mib: DEFAULT_DISK_MIB,
    default_exec_timeout_ms: DEFAULT_EXEC_TIMEOUT_MS,
  },
};

export function fleetLimitsOf(
  machineType: FleetMachineType,
  resources?: SandboxResources,
): FleetResourceLimits {
  if (resources) {
    return {
      vcpus: resources.vcpus,
      memory_mib: resources.memoryMib,
      disk_mib: resources.diskMib,
      default_exec_timeout_ms: DEFAULT_EXEC_TIMEOUT_MS,
    };
  }

  return LIMITS_MAP[machineType];
}

export const fleetApiKey = () => sandboxSettingsOf("fleet")?.apiKey.trim() || null;

export function fleetApiBase(configured = sandboxSettingsOf("fleet")?.base) {
  const raw = configured?.trim() ?? "";

  if (!raw) throw new UnavailableError("The Fleet server address is not set");

  const stripped = raw.replace(/\/+$/, "").replace(/\/v1$/, "");

  try {
    const url = new URL(stripped);

    if (url.protocol !== "https:" && url.protocol !== "http:")
      throw new UnavailableError("The Fleet server address must be an http or https address");
  } catch (error) {
    throw error instanceof UnavailableError
      ? error
      : new UnavailableError("The Fleet server address must be an http or https address");
  }

  return stripped;
}

export function fleetConfigured() {
  const settings = sandboxSettingsOf("fleet");

  if (!settings || !settings.apiKey.trim() || !settings.base.trim()) return false;

  try {
    fleetApiBase(settings.base);
    return true;
  } catch {
    return false;
  }
}

export function fleetOwner() {
  return process.env.AVEN_FLEET_OWNER?.trim() || DEFAULT_OWNER;
}

export function fleetImage() {
  return process.env.AVEN_FLEET_IMAGE?.trim() || undefined;
}

export function fleetAutoStopSeconds() {
  const configured = Number(process.env.AVEN_FLEET_AUTO_STOP_SECONDS);

  return Number.isInteger(configured) && configured >= 60 ? configured : AUTO_STOP_SECONDS;
}

export function fleetRelease(env: string | undefined = process.env.AVEN_VERSION) {
  return isRelease(env) ? env : undefined;
}

type RunnerUrlEnv = {
  BETTER_AUTH_URL?: string;
};

export function fleetRunnerUrl(
  env: RunnerUrlEnv = { BETTER_AUTH_URL: process.env.BETTER_AUTH_URL },
  explicit = sandboxSettingsOf("fleet")?.runnerUrl,
) {
  const origin = (env.BETTER_AUTH_URL ?? "http://localhost:5173").replace(/\/$/, "");
  const raw = (explicit?.trim() || `${origin}/api`).replace(/\/$/, "");
  const message =
    "The address a Fleet sandbox uses to reach this server must be an http or https address";

  try {
    const url = new URL(raw);

    if (url.protocol !== "https:" && url.protocol !== "http:") throw new UnavailableError(message);
  } catch (error) {
    throw error instanceof UnavailableError ? error : new UnavailableError(message);
  }

  return raw;
}
