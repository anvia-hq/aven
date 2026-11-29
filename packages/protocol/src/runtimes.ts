import { BOAT_MACHINE_TYPES } from "./runtime-wire";
import type {
  BoatMachineType,
  CloudMachineSize,
  CloudMachineSizeCatalog,
  SandboxResources,
} from "./types";

export const RUNTIME_NAME_MAX = 100;

export const RUNNER_TOKEN_PREFIX = "avrt_";

export const RUNNER_TOKEN_MIN_LENGTH = 32;

export function isRunnerTokenFormat(token: string) {
  return token.startsWith(RUNNER_TOKEN_PREFIX) && token.length >= RUNNER_TOKEN_MIN_LENGTH;
}

export const SANDBOX_PROVIDERS = ["boat", "lizard", "sprites", "fleet"] as const;

export const CLOUD_MACHINE_SIZE_ID = /^[a-z0-9][a-z0-9-]{0,31}$/;

export const DEFAULT_SANDBOX_DISK_GB = 60;

export const DEFAULT_CLOUD_MACHINE_SIZE_ID = "default";

export const DEFAULT_CLOUD_MACHINE_SIZES: readonly CloudMachineSize[] = [
  { id: "small", label: "Small", vcpus: 2, memoryGb: 2, diskGb: DEFAULT_SANDBOX_DISK_GB },
  { id: "default", label: "Standard", vcpus: 4, memoryGb: 4, diskGb: DEFAULT_SANDBOX_DISK_GB },
  { id: "large", label: "Large", vcpus: 4, memoryGb: 8, diskGb: DEFAULT_SANDBOX_DISK_GB },
  { id: "xlarge", label: "XLarge", vcpus: 8, memoryGb: 16, diskGb: DEFAULT_SANDBOX_DISK_GB },
];

export function defaultCloudMachineSizeCatalog(): CloudMachineSizeCatalog {
  return {
    defaultSizeId: DEFAULT_CLOUD_MACHINE_SIZE_ID,
    sizes: DEFAULT_CLOUD_MACHINE_SIZES.map((size) => ({ ...size })),
  };
}

const KNOWN_MACHINE_TYPES = new Set<string>(BOAT_MACHINE_TYPES);

export function nearestMachineType(size: CloudMachineSize): BoatMachineType {
  if (KNOWN_MACHINE_TYPES.has(size.id)) return size.id as BoatMachineType;

  if (size.memoryGb <= 2 && size.vcpus <= 2) return "small";

  if (size.memoryGb <= 4 && size.vcpus <= 4) return "default";

  if (size.memoryGb <= 8 && size.vcpus <= 4) return "large";

  return "xlarge";
}

export function sandboxResourcesOf(size: CloudMachineSize): SandboxResources {
  return {
    vcpus: size.vcpus,
    memoryMib: size.memoryGb * 1024,
    diskMib: size.diskGb * 1024,
  };
}

export function formatMachineSizeSpecs(
  size: Pick<CloudMachineSize, "vcpus" | "memoryGb" | "diskGb">,
) {
  return `${size.vcpus} vCPU · ${size.memoryGb} GB RAM · ${size.diskGb} GB disk`;
}
