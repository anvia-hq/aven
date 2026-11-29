import type { SandboxResources } from "@aven/protocol/types";
import { fleetApiBase, fleetAutoStopSeconds, fleetLimitsOf, fleetOwner } from "./config";
import type { FleetExecResult, FleetMachineType, FleetSandbox, FleetSavedSnapshot } from "./types";

const FLEET_ID = /^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/;

const REQUEST_TIMEOUT_MS = 120_000;

const SNAPSHOT_TIMEOUT_MS = 11 * 60_000;

const MIN_TIMEOUT_MS = 1_000;

const MAX_TIMEOUT_MS = 2_147_483_647;

const MAX_TTL_SECONDS = 365 * 24 * 60 * 60;

const decoder = new TextDecoder();

export class FleetApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
    readonly details?: Record<string, unknown>,
  ) {
    super(message);
  }
}

function redact(text: string, apiKey?: string) {
  let out = text
    .replaceAll(/Bearer\s+\S+/gi, "Bearer …")
    .replaceAll(/avrt_[A-Za-z0-9_-]+/g, "avrt_…");

  if (apiKey && apiKey.length >= 6) out = out.replaceAll(apiKey, "…");

  return out;
}

function safeText(text: string, apiKey?: string) {
  const cleaned = redact(text, apiKey).trim();

  return cleaned.length === 0 || cleaned.length > 240 ? "" : cleaned;
}

function publicMessage(status: number, code: string, message: string, apiKey?: string) {
  const safe = safeText(message, apiKey);

  if (status === 401) return "Fleet rejected this API token";

  if (status === 403) return safe || "This Fleet server refused the request";

  if (status === 404) {
    if (code === "image_not_found") return safe || "The configured Fleet image is not pulled";

    if (code === "snapshot_not_found") return "The Fleet snapshot is gone";

    return "The Fleet sandbox is gone";
  }

  if (status === 409) return safe || "The Fleet sandbox cannot perform that transition";

  if (status === 429) return safe || "Fleet's sandbox limit was reached; try again shortly";

  if (status === 503) return safe || "Fleet has no capacity ready; try again shortly";

  if (status === 0) return "Could not reach the Fleet server";

  return safe || `Fleet request failed (${status}${code ? ` ${code}` : ""})`;
}

function asRecord(value: unknown) {
  if (!value || typeof value !== "object" || Array.isArray(value)) return undefined;

  return value as Record<string, unknown>;
}

const asString = (value: unknown) => (typeof value === "string" ? value : "");

const asNumber = (value: unknown) =>
  typeof value === "number" && Number.isFinite(value) ? value : null;

function decodeBytes(value: unknown) {
  if (typeof value === "string") return value;

  if (Array.isArray(value)) {
    const bytes = new Uint8Array(value.length);

    for (let i = 0; i < value.length; i++) {
      const n = value[i];
      bytes[i] = typeof n === "number" ? n & 0xff : 0;
    }

    return decoder.decode(bytes);
  }

  return "";
}

function failureOf(parsed: unknown, status: number, apiKey?: string) {
  const body = asRecord(parsed);
  const code = asString(body?.code);
  const message = asString(body?.error) || asString(body?.message);
  return new FleetApiError(status, code, publicMessage(status, code, message, apiKey), body);
}

function sandboxOf(parsed: unknown): FleetSandbox {
  const body = asRecord(parsed);
  const id = asString(body?.id);

  if (!FLEET_ID.test(id))
    throw new FleetApiError(0, "invalid_sandbox_id", "Fleet returned an unexpected sandbox id");

  return {
    id,
    state: asString(body?.state).toLowerCase(),
  };
}

function snapshotOf(parsed: unknown): FleetSavedSnapshot {
  const body = asRecord(parsed);
  const id = asString(body?.id);

  if (!FLEET_ID.test(id))
    throw new FleetApiError(0, "invalid_snapshot_id", "Fleet returned an unexpected snapshot id");

  return {
    name: id,
    status: "ready",
    error: null,
  };
}

function execResultOf(parsed: unknown): FleetExecResult {
  const body = asRecord(parsed);
  return {
    stdout: decodeBytes(body?.stdout),
    stderr: decodeBytes(body?.stderr),
    exitCode: asNumber(body?.exit_code) ?? 1,
    timedOut: body?.timed_out === true,
  };
}

function clampTimeout(ms: number) {
  if (!Number.isFinite(ms)) return REQUEST_TIMEOUT_MS;

  return Math.min(MAX_TIMEOUT_MS, Math.max(MIN_TIMEOUT_MS, Math.floor(ms)));
}

function ttlMsOf(ttlSeconds: number | undefined) {
  const raw =
    ttlSeconds !== undefined && Number.isFinite(ttlSeconds) ? ttlSeconds : fleetAutoStopSeconds();
  const clamped = Math.min(MAX_TTL_SECONDS, Math.max(60, Math.floor(raw)));
  return clamped * 1000;
}

export class FleetClient {
  #fetch: typeof fetch;
  #base: string;
  #owner: string;

  constructor(fetchFn: typeof fetch = fetch, base = fleetApiBase(), owner = fleetOwner()) {
    this.#fetch = fetchFn;
    this.#base = base.replace(/\/+$/, "").replace(/\/v1$/, "");
    this.#owner = owner;
  }

  async createSandbox(
    apiKey: string,
    options: {
      machineType: FleetMachineType;
      resources?: SandboxResources;
      image?: string;
      ttlSeconds?: number;
    },
  ) {
    const ttlMs = ttlMsOf(options.ttlSeconds);
    const payload: Record<string, unknown> = {
      limits: fleetLimitsOf(options.machineType, options.resources),
      egress: { mode: "unrestricted" },
      ttl_ms: ttlMs,
      idle_timeout_ms: ttlMs,
    };

    if (options.image) payload.image = options.image;

    return sandboxOf(await this.#request("POST", "/v1/sandboxes", apiKey, payload));
  }

  async forkSnapshot(
    apiKey: string,
    snapshotId: string,
    options: {
      machineType: FleetMachineType;
      resources?: SandboxResources;
      ttlSeconds?: number;
    },
  ) {
    const ttlMs = ttlMsOf(options.ttlSeconds);
    return sandboxOf(
      await this.#request("POST", `${this.#snapshotPath(snapshotId)}/fork`, apiKey, {
        limits: fleetLimitsOf(options.machineType, options.resources),
        egress: { mode: "unrestricted" },
        ttl_ms: ttlMs,
        idle_timeout_ms: ttlMs,
      }),
    );
  }

  async getSandbox(apiKey: string, sandboxId: string) {
    return sandboxOf(await this.#request("GET", this.#sandboxPath(sandboxId), apiKey));
  }

  async start(apiKey: string, sandboxId: string) {
    return sandboxOf(await this.#request("POST", `${this.#sandboxPath(sandboxId)}/start`, apiKey));
  }

  async stop(apiKey: string, sandboxId: string) {
    return sandboxOf(await this.#request("POST", `${this.#sandboxPath(sandboxId)}/stop`, apiKey));
  }

  async extend(apiKey: string, sandboxId: string, ttlSeconds?: number) {
    const ttlMs = ttlMsOf(ttlSeconds);
    return sandboxOf(
      await this.#request("PATCH", this.#sandboxPath(sandboxId), apiKey, {
        ttl_ms: ttlMs,
        idle_timeout_ms: null,
        touch: true,
      }),
    );
  }

  async destroy(apiKey: string, sandboxId: string) {
    await this.#request("DELETE", `${this.#sandboxPath(sandboxId)}?force=true`, apiKey);
  }

  async exec(
    apiKey: string,
    sandboxId: string,
    command: string[],
    options?: {
      cwd?: string;
      env?: Record<string, string>;
      timeoutMs?: number;
    },
  ) {
    const timeoutMs = clampTimeout(options?.timeoutMs ?? REQUEST_TIMEOUT_MS);
    const payload: Record<string, unknown> = {
      command,
      timeout_ms: timeoutMs,
    };

    if (options?.cwd) payload.cwd = options.cwd;

    if (options?.env && Object.keys(options.env).length > 0) payload.env = options.env;

    const result = execResultOf(
      await this.#request(
        "POST",
        `${this.#sandboxPath(sandboxId)}/exec`,
        apiKey,
        payload,
        timeoutMs + 15_000,
      ),
    );

    if (result.timedOut)
      throw new FleetApiError(
        504,
        "exec_timeout",
        "The command inside the Fleet sandbox timed out",
      );

    if (result.exitCode !== 0) {
      const output = safeText(result.stderr || result.stdout, apiKey);
      throw new FleetApiError(
        500,
        "exec_failed",
        output || `The command inside the Fleet sandbox exited with code ${result.exitCode}`,
      );
    }

    return result;
  }

  async saveSnapshot(apiKey: string, sandboxId: string) {
    return snapshotOf(
      await this.#request(
        "POST",
        `${this.#sandboxPath(sandboxId)}/snapshots`,
        apiKey,
        { include_memory: false },
        SNAPSHOT_TIMEOUT_MS,
      ),
    );
  }

  async getSnapshot(apiKey: string, snapshotId: string) {
    return snapshotOf(await this.#request("GET", this.#snapshotPath(snapshotId), apiKey));
  }

  async deleteSnapshot(apiKey: string, snapshotId: string) {
    await this.#request("DELETE", this.#snapshotPath(snapshotId), apiKey);
  }

  #sandboxPath(sandboxId: string) {
    if (!FLEET_ID.test(sandboxId))
      throw new FleetApiError(0, "invalid_sandbox_id", "The saved Fleet sandbox id is not usable");

    return `/v1/sandboxes/${encodeURIComponent(sandboxId)}`;
  }

  #snapshotPath(snapshotId: string) {
    if (!FLEET_ID.test(snapshotId))
      throw new FleetApiError(
        0,
        "invalid_snapshot_id",
        "The saved Fleet snapshot id is not usable",
      );

    return `/v1/snapshots/${encodeURIComponent(snapshotId)}`;
  }

  async #request(
    method: string,
    path: string,
    apiKey: string,
    body?: unknown,
    timeoutMs = REQUEST_TIMEOUT_MS,
  ) {
    const headers: Record<string, string> = {
      authorization: `Bearer ${apiKey}`,
      "x-fleet-owner": this.#owner,
    };

    if (body !== undefined) headers["content-type"] = "application/json";

    let response: Response;

    try {
      response = await this.#fetch(`${this.#base}${path}`, {
        method,
        headers,
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: AbortSignal.timeout(clampTimeout(timeoutMs)),
      });
    } catch (error) {
      if (error instanceof Error && error.name === "TimeoutError")
        throw new FleetApiError(504, "request_timeout", "The Fleet server took too long to answer");

      throw new FleetApiError(0, "network_error", "Could not reach the Fleet server");
    }

    const text = await response.text();
    let parsed: unknown;
    let invalidJson = false;

    if (text) {
      try {
        parsed = JSON.parse(text);
      } catch {
        invalidJson = true;
      }
    }

    if (!response.ok) {
      if (!invalidJson && parsed !== undefined) throw failureOf(parsed, response.status, apiKey);

      throw new FleetApiError(
        response.status,
        "",
        publicMessage(response.status, "", text, apiKey),
      );
    }

    if (invalidJson) {
      throw new FleetApiError(
        response.status,
        "invalid_json",
        "Fleet returned a response that is not JSON",
      );
    }

    return parsed;
  }
}
