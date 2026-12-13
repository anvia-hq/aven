import { afterAll, describe, expect, test } from "bun:test";

import { db } from "@aven/db/client";
import { computerUsage } from "@aven/db/schema/computer-usage";
import { runtimes } from "@aven/db/schema/runtimes";
import { LIZARD_RUNTIME_ID } from "@aven/sandbox/cloud-config";
import { eq } from "drizzle-orm";

import { computerUsageService } from "../runtimes/computer-usage";
import { threadsService } from "../threads/service";
import { clearSandboxPlatform, useSandboxPlatform } from "../../testing/sandbox-platform";
import { createCloudReconciler } from "./reconciler";
import { cloudSandboxStore } from "./sandbox-store";

const run = process.env.DATABASE_URL ? describe : describe.skip;

run(
  "cloud reconciler cleans up externally stopped or vanished sandboxes (real postgres)",
  async () => {
    const { seedOrgPair } = await import("../../testing/seed-org-pair");
    const { seedProject } = await import("../../testing/seed-project");
    const { userId, orgA, cleanup } = await seedOrgPair();
    const [kept] = await db.select().from(runtimes).where(eq(runtimes.id, LIZARD_RUNTIME_ID));

    await useSandboxPlatform("lizard", "liz_test_key_for_reconciler");

    afterAll(async () => {
      await cleanup();

      if (!kept) await db.delete(runtimes).where(eq(runtimes.id, LIZARD_RUNTIME_ID));

      clearSandboxPlatform();
    });

    async function runningComputer(name: string, externalId: string) {
      const { project } = await seedProject(orgA, userId, null, name);
      const thread = await threadsService.create(orgA, userId, {
        projectId: project.id,
        runtimeId: LIZARD_RUNTIME_ID,
      });
      const [row] = await db.select().from(runtimes).where(eq(runtimes.id, thread.runtimeId));
      await db
        .update(runtimes)
        .set({ boatSandboxId: externalId })
        .where(eq(runtimes.id, thread.runtimeId));
      await cloudSandboxStore.setExternalId(thread.runtimeId, externalId);
      await cloudSandboxStore.markRunning(thread.runtimeId, 12 * 3_600_000);
      await computerUsageService.opened(row!);
      return thread.runtimeId;
    }

    const usageRows = (runtimeId: string) =>
      db.select().from(computerUsage).where(eq(computerUsage.runtimeId, runtimeId));

    test("marks vanished and stopped disconnected sandboxes inactive and closes their usage", async () => {
      const vanishedId = await runningComputer("rec-vanished", "bx_22222222");
      const archivedId = await runningComputer("rec-archived", "bx_33333333");
      const blipId = await runningComputer("rec-blip", "bx_44444444");
      await cloudSandboxStore.markExtended(blipId);

      expect(await computerUsageService.runningIn(orgA)).toBe(3);

      const reconciler = createCloudReconciler({
        intervalMs: 60_000,
        hub: {
          get: () => undefined,
          drainRuntime: () => undefined,
          cancelRuntime: () => undefined,
        },
        running: () => false,
        lastEventAt: () => Date.now(),
        probe: async (_provider, sandboxId) => {
          if (sandboxId === "bx_22222222") return "absent";

          if (sandboxId === "bx_33333333") return "stopped";

          return "running";
        },
      });

      await reconciler.sweep(Date.now());

      expect((await cloudSandboxStore.get(vanishedId))?.state).toBe("absent");
      expect((await cloudSandboxStore.get(archivedId))?.state).toBe("stopped");
      expect((await cloudSandboxStore.get(blipId))?.state).toBe("running");

      const [vanishedRuntime] = await db
        .select({ boatSandboxId: runtimes.boatSandboxId })
        .from(runtimes)
        .where(eq(runtimes.id, vanishedId));
      expect(vanishedRuntime?.boatSandboxId).toBeNull();

      expect((await usageRows(vanishedId))[0]?.stoppedAt).not.toBeNull();
      expect((await usageRows(archivedId))[0]?.stoppedAt).not.toBeNull();
      expect((await usageRows(blipId))[0]?.stoppedAt).toBeNull();
      expect(await computerUsageService.runningIn(orgA)).toBe(1);
    });

    test("keeps a running sandbox alive when a bot reply is active on it", async () => {
      const botSandboxId = await runningComputer("rec-bot-active", "bx_55555555");
      await cloudSandboxStore.markExtended(botSandboxId);
      const farFuture = Date.now() + 60 * 60_000;
      const reconciler = createCloudReconciler({
        intervalMs: 60_000,
        hub: {
          get: (id) => (id === botSandboxId ? ({} as never) : undefined),
          drainRuntime: () => undefined,
          cancelRuntime: () => undefined,
        },
        running: () => false,
        botRunning: (runtimeId) => runtimeId === botSandboxId,
        lastEventAt: () => 0,
      });

      await reconciler.sweep(farFuture);

      expect((await cloudSandboxStore.get(botSandboxId))?.state).toBe("running");
    });
  },
);
