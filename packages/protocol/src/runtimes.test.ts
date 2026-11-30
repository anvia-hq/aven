import { describe, expect, test } from "bun:test";

import {
  DEFAULT_SANDBOX_DISK_GB,
  defaultCloudMachineSizeCatalog,
  formatMachineSizeSpecs,
  nearestMachineType,
  sandboxResourcesOf,
} from "./runtimes";

describe("cloud machine sizes", () => {
  test("default catalog ships 60 GB disk across all sizes with Standard as default", () => {
    const catalog = defaultCloudMachineSizeCatalog();

    expect(catalog.defaultSizeId).toBe("default");
    expect(catalog.sizes.length).toBeGreaterThanOrEqual(4);
    expect(catalog.sizes.every((size) => size.diskGb === DEFAULT_SANDBOX_DISK_GB)).toBe(true);
    expect(DEFAULT_SANDBOX_DISK_GB).toBe(60);
  });

  test("maps known and custom sizes to provider tiers and MiB resources", () => {
    expect(
      nearestMachineType({
        id: "default",
        label: "Big Default",
        vcpus: 16,
        memoryGb: 32,
        diskGb: 100,
      }),
    ).toBe("xlarge");
    expect(
      nearestMachineType({ id: "tiny", label: "Tiny", vcpus: 1, memoryGb: 2, diskGb: 60 }),
    ).toBe("small");
    expect(
      nearestMachineType({ id: "dev-4", label: "Dev 4", vcpus: 4, memoryGb: 4, diskGb: 60 }),
    ).toBe("default");
    expect(
      nearestMachineType({ id: "dev-8", label: "Dev 8", vcpus: 4, memoryGb: 8, diskGb: 60 }),
    ).toBe("large");
    expect(
      nearestMachineType({ id: "heavy", label: "Heavy", vcpus: 12, memoryGb: 32, diskGb: 200 }),
    ).toBe("xlarge");

    const heavy = { id: "heavy", label: "Heavy", vcpus: 12, memoryGb: 32, diskGb: 200 };
    expect(sandboxResourcesOf(heavy)).toEqual({
      vcpus: 12,
      memoryMib: 32 * 1024,
      diskMib: 200 * 1024,
    });
    expect(formatMachineSizeSpecs(heavy)).toBe("12 vCPU · 32 GB RAM · 200 GB disk");
  });
});
