import { db } from "@aven/db/client";
import { cloudProviderConfigs } from "@aven/db/schema/cloud-provider-configs";
import { cloudSandboxes } from "@aven/db/schema/cloud-sandboxes";
import { computerUsage } from "@aven/db/schema/computer-usage";
import { runtimes } from "@aven/db/schema/runtimes";
import type { BoatMachineType } from "@aven/protocol/types";
import { CLOUD_TEMPLATE_IDS } from "@aven/sandbox/cloud-config";
import { computeRunCostMicros } from "@aven/sandbox/lifecycle";
import { and, count, eq, isNull, ne, notInArray, or } from "drizzle-orm";

import type { ComputerRuntime } from "./types";

const DEFAULT_COMPUTE_MICROS_PER_HOUR = 32_400;
const INACTIVE_SANDBOX_STATES = ["stopped", "deleting", "delete_failed"] as const;

const isCloudComputer = (runtime: ComputerRuntime) =>
  runtime.parentRuntimeId !== null && CLOUD_TEMPLATE_IDS.includes(runtime.parentRuntimeId);

export const computerUsageService = {
  async opened(
    runtime: ComputerRuntime & {
      providerConfigId?: string | null;
      machineType?: BoatMachineType | null;
    },
  ) {
    if (!isCloudComputer(runtime)) return;

    await db
      .insert(computerUsage)
      .values({
        runtimeId: runtime.id,
        organizationId: runtime.organizationId,
        userId: runtime.ownerId,
        provider: runtime.provider,
        providerConfigId: runtime.providerConfigId ?? null,
        machineType: runtime.machineType ?? null,
      })
      .onConflictDoNothing();
  },

  async closed(runtimeId: string, now = new Date()) {
    const [open] = await db
      .select({
        id: computerUsage.id,
        startedAt: computerUsage.startedAt,
        providerConfigId: computerUsage.providerConfigId,
      })
      .from(computerUsage)
      .where(and(eq(computerUsage.runtimeId, runtimeId), isNull(computerUsage.stoppedAt)))
      .limit(1);

    if (!open) return;

    let rate = DEFAULT_COMPUTE_MICROS_PER_HOUR;

    if (open.providerConfigId) {
      const [config] = await db
        .select({ compute: cloudProviderConfigs.computeMicrosPerHour })
        .from(cloudProviderConfigs)
        .where(eq(cloudProviderConfigs.id, open.providerConfigId))
        .limit(1);

      if (config?.compute) rate = config.compute;
    }

    const estimatedCostMicros = computeRunCostMicros(
      now.getTime() - open.startedAt.getTime(),
      rate,
    );
    await db
      .update(computerUsage)
      .set({ stoppedAt: now, estimatedCostMicros })
      .where(eq(computerUsage.id, open.id));
  },

  async closeAll() {
    await db
      .update(computerUsage)
      .set({ stoppedAt: new Date() })
      .where(isNull(computerUsage.stoppedAt));
  },

  async closeOrphaned(isConnected: (runtimeId: string) => boolean, now = new Date()) {
    const rows = await db
      .select({
        runtimeId: computerUsage.runtimeId,
        revokedAt: runtimes.revokedAt,
        sandboxState: cloudSandboxes.state,
      })
      .from(computerUsage)
      .leftJoin(runtimes, eq(runtimes.id, computerUsage.runtimeId))
      .leftJoin(cloudSandboxes, eq(cloudSandboxes.runtimeId, computerUsage.runtimeId))
      .where(isNull(computerUsage.stoppedAt));

    let closedCount = 0;

    for (const row of rows) {
      const inactive =
        row.revokedAt !== null ||
        row.sandboxState === "stopped" ||
        row.sandboxState === "deleting" ||
        row.sandboxState === "delete_failed" ||
        (row.sandboxState === "absent" && !isConnected(row.runtimeId));

      if (!inactive) continue;

      await this.closed(row.runtimeId, now);
      closedCount += 1;
    }

    return closedCount;
  },

  async runningIn(organizationId: string, exceptRuntimeId?: string) {
    const [row] = await db
      .select({ total: count() })
      .from(computerUsage)
      .innerJoin(runtimes, eq(runtimes.id, computerUsage.runtimeId))
      .leftJoin(cloudSandboxes, eq(cloudSandboxes.runtimeId, computerUsage.runtimeId))
      .where(
        and(
          eq(computerUsage.organizationId, organizationId),
          isNull(computerUsage.stoppedAt),
          isNull(runtimes.revokedAt),
          or(
            isNull(cloudSandboxes.state),
            notInArray(cloudSandboxes.state, [...INACTIVE_SANDBOX_STATES]),
          ),
          exceptRuntimeId === undefined ? undefined : ne(computerUsage.runtimeId, exceptRuntimeId),
        ),
      );

    return row?.total ?? 0;
  },
};
