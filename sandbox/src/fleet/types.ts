import type { CloudSandboxProvider, SandboxClock, SandboxRecord, SandboxRunner } from "../types";
import type { FleetClient } from "./client";

export type FleetMachineType = "small" | "default" | "large" | "xlarge";

export type FleetResourceLimits = {
  vcpus: number;
  memory_mib: number;
  disk_mib: number;
  default_exec_timeout_ms: number;
};

export type FleetSandbox = {
  id: string;
  state: string;
};

export type FleetSavedSnapshot = {
  name: string;
  status: "saving" | "ready" | "failed";
  error: string | null;
};

export type FleetExecResult = {
  stdout: string;
  stderr: string;
  exitCode: number;
  timedOut: boolean;
};

export type FleetProvider<T extends SandboxRunner = SandboxRunner> = CloudSandboxProvider<T> & {
  destroy(sandboxId: string): Promise<void>;
};

export type FleetWake = {
  record: SandboxRecord;
  client: FleetClient;
  runnerUrl: string;
  image?: string;
  release?: string;
  autoStopSeconds?: number;
  saveSandboxId: (sandboxId: string) => Promise<void>;
  connected: () => boolean;
  forget?: () => void;
  clock?: SandboxClock;
  readyTimeoutMs?: number;
  settleMs?: number;
  connectTimeoutMs?: number;
};

export type FleetProviderDeps<T extends SandboxRunner> = {
  hub: {
    get(runtimeId: string): T | undefined;
    disconnect?(runtimeId: string, reason: string): void;
  };
  record(input: { runtimeId: string; revoked?: boolean }): Promise<SandboxRecord | null>;
  saveSandboxId(runtimeId: string, sandboxId: string): Promise<void>;
  clock?: SandboxClock;
  apiKey?: () => string | null;
  client?: () => FleetClient;
  runnerUrl?: () => string;
  image?: () => string | undefined;
  release?: () => string | undefined;
};
