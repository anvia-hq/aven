import { UnavailableError } from "@aven/server-kit/errors";

import { FleetApiError, type FleetClient } from "./client";
import type { SandboxRecord } from "../types";

const ALREADY_STOPPED = new Set(["stopped", "stopping", "destroyed", "failed"]);

export async function stopFleetSandbox(record: SandboxRecord, client: FleetClient) {
  if (!record.sandboxId) return;

  try {
    const sandbox = await client.getSandbox(record.apiKey, record.sandboxId);

    if (ALREADY_STOPPED.has(sandbox.state)) return;

    await client.stop(record.apiKey, record.sandboxId);
  } catch (error) {
    if (!(error instanceof FleetApiError))
      throw new UnavailableError("Could not reach the Fleet server");

    if ([401, 403, 404, 409].includes(error.status)) {
      console.error(`Could not stop Fleet sandbox ${record.sandboxId}: ${error.message}`);
      return;
    }

    throw new UnavailableError(error.message);
  }
}

export async function destroyFleetSandbox(apiKey: string, sandboxId: string, client: FleetClient) {
  try {
    await client.destroy(apiKey, sandboxId);
  } catch (error) {
    if (!(error instanceof FleetApiError && error.status === 404)) throw error;
  }
}
