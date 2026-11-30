import { afterAll, beforeAll, describe, expect, test } from "bun:test";

import { db } from "@aven/db/client";
import { cloudSandboxes } from "@aven/db/schema/cloud-sandboxes";
import { platformSettings } from "@aven/db/schema/platform-settings";
import { runtimes } from "@aven/db/schema/runtimes";
import { FLEET_RUNTIME_ID } from "@aven/sandbox/cloud-id";
import { eq } from "drizzle-orm";

import { keepPlatformSettings } from "../../testing/kept-platform-settings";
import { clearSandboxPlatform, useSandboxPlatform } from "../../testing/sandbox-platform";
import { projectsService } from "../projects/service";
import { runtimesService } from "../runtimes/service";
import { saveCloudMachineSizesBody } from "./schema";
import { cloudSizesService } from "./service";

const run = process.env.DATABASE_URL ? describe : describe.skip;

describe("saveCloudMachineSizesBody", () => {
  test("rejects duplicate IDs, missing default, and invalid slugs", () => {
    expect(
      saveCloudMachineSizesBody.safeParse({
        defaultSizeId: "std",
        sizes: [
          { id: "std", label: "Standard", vcpus: 4, memoryGb: 8, diskGb: 60 },
          { id: "std", label: "Duplicate", vcpus: 8, memoryGb: 16, diskGb: 60 },
        ],
      }).success,
    ).toBe(false);

    expect(
      saveCloudMachineSizesBody.safeParse({
        defaultSizeId: "missing",
        sizes: [{ id: "std", label: "Standard", vcpus: 4, memoryGb: 8, diskGb: 60 }],
      }).success,
    ).toBe(false);

    expect(
      saveCloudMachineSizesBody.safeParse({
        defaultSizeId: "Bad ID",
        sizes: [{ id: "Bad ID", label: "Bad", vcpus: 4, memoryGb: 8, diskGb: 60 }],
      }).success,
    ).toBe(false);
  });
});

run("cloud machine sizes (postgres)", async () => {
  keepPlatformSettings(["cloud_machine_sizes"], { cleared: true });

  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const [keptFleet] = await db.select().from(runtimes).where(eq(runtimes.id, FLEET_RUNTIME_ID));

  beforeAll(async () => {
    await useSandboxPlatform("fleet", "fleet_test_key");
  });

  afterAll(async () => {
    await cleanup();

    if (!keptFleet) await db.delete(runtimes).where(eq(runtimes.id, FLEET_RUNTIME_ID));

    clearSandboxPlatform();
  });

  test("returns the 60 GB default catalog when nothing is saved, saves custom sizes, and resets cleanly", async () => {
    const initial = await cloudSizesService.current();
    expect(initial.defaultSizeId).toBe("default");
    expect(initial.sizes.every((size) => size.diskGb === 60)).toBe(true);

    const saved = await cloudSizesService.save({
      defaultSizeId: "dev",
      sizes: [
        { id: "dev", label: "Dev", vcpus: 4, memoryGb: 8, diskGb: 60 },
        { id: "heavy", label: "Heavy", vcpus: 16, memoryGb: 32, diskGb: 120 },
      ],
    });
    expect(saved.defaultSizeId).toBe("dev");
    expect(saved.sizes).toHaveLength(2);
    expect(await cloudSizesService.has("heavy")).toBe(true);
    expect(await cloudSizesService.has("unknown")).toBe(false);
    expect((await cloudSizesService.resolve(null)).id).toBe("dev");
    expect((await cloudSizesService.resolve("heavy")).vcpus).toBe(16);
    expect((await cloudSizesService.resolve("removed-size")).id).toBe("dev");

    const reset = await cloudSizesService.reset();
    expect(reset.defaultSizeId).toBe("default");
    expect(reset.sizes.length).toBeGreaterThanOrEqual(4);
  });

  test("falls back to defaults when stored JSON is corrupted", async () => {
    await db
      .insert(platformSettings)
      .values({ key: "cloud_machine_sizes", value: "{bad-json" })
      .onConflictDoUpdate({ target: platformSettings.key, set: { value: "{bad-json" } });

    const catalog = await cloudSizesService.current();
    expect(catalog.defaultSizeId).toBe("default");
    expect(catalog.sizes.every((size) => size.diskGb === 60)).toBe(true);
  });

  test("new cloud sandboxes use the platform default unless overridden per project", async () => {
    await cloudSizesService.save({
      defaultSizeId: "builder",
      sizes: [
        { id: "builder", label: "Builder", vcpus: 4, memoryGb: 8, diskGb: 60 },
        { id: "monolith", label: "Monolith", vcpus: 12, memoryGb: 24, diskGb: 150 },
      ],
    });

    const { project } = await seedProject(orgA, userId, null, "size-test-repo");
    expect(project.sandboxSize).toBeNull();

    const defaultSandbox = await runtimesService.createCloudSandbox(
      orgA,
      userId,
      FLEET_RUNTIME_ID,
      project.id,
    );
    const defaultRecord = await runtimesService.cloudRecord(defaultSandbox.id, "fleet");
    expect(defaultRecord?.machineType).toBe("large");
    expect(defaultRecord?.resources).toEqual({
      vcpus: 4,
      memoryMib: 8 * 1024,
      diskMib: 60 * 1024,
    });

    await expect(
      projectsService.update(orgA, userId, project.id, { sandboxSize: "nonexistent" }),
    ).rejects.toThrow("not available");

    const updated = await projectsService.update(orgA, userId, project.id, {
      sandboxSize: "monolith",
    });
    expect(updated.sandboxSize).toBe("monolith");

    const overrideSandbox = await runtimesService.createCloudSandbox(
      orgA,
      userId,
      FLEET_RUNTIME_ID,
      project.id,
    );
    const overrideRecord = await runtimesService.cloudRecord(overrideSandbox.id, "fleet");
    expect(overrideRecord?.machineType).toBe("xlarge");
    expect(overrideRecord?.resources).toEqual({
      vcpus: 12,
      memoryMib: 24 * 1024,
      diskMib: 150 * 1024,
    });

    const [sandboxRow] = await db
      .select()
      .from(cloudSandboxes)
      .where(eq(cloudSandboxes.runtimeId, overrideSandbox.id));
    expect(sandboxRow).toMatchObject({
      sizeId: "monolith",
      vcpus: 12,
      memoryMib: 24 * 1024,
      diskMib: 150 * 1024,
    });

    await cloudSizesService.save({
      defaultSizeId: "builder",
      sizes: [{ id: "builder", label: "Builder", vcpus: 4, memoryGb: 8, diskGb: 60 }],
    });

    const preservedRecord = await runtimesService.cloudRecord(overrideSandbox.id, "fleet");
    expect(preservedRecord?.resources).toEqual({
      vcpus: 12,
      memoryMib: 24 * 1024,
      diskMib: 150 * 1024,
    });

    const fallbackSandbox = await runtimesService.createCloudSandbox(
      orgA,
      userId,
      FLEET_RUNTIME_ID,
      project.id,
    );
    const fallbackRecord = await runtimesService.cloudRecord(fallbackSandbox.id, "fleet");
    expect(fallbackRecord?.resources).toEqual({
      vcpus: 4,
      memoryMib: 8 * 1024,
      diskMib: 60 * 1024,
    });

    const cleared = await projectsService.update(orgA, userId, project.id, { sandboxSize: null });
    expect(cleared.sandboxSize).toBeNull();

    const { runtime } = await runtimesService.create(orgA, userId, { name: "folder-host" });
    await runtimesService.setDirectories(runtime.id, ["/tmp"]);
    const folderProject = await projectsService.addFolder(orgA, userId, {
      runtimeId: runtime.id,
      path: "/tmp/local-folder-size-test",
    });
    await expect(
      projectsService.update(orgA, userId, folderProject.id, { sandboxSize: "builder" }),
    ).rejects.toThrow("folder project");

    await cloudSizesService.reset();
  });
});
