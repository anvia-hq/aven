import { afterEach, describe, expect, test } from "bun:test";

import { boatModule } from "./boat/module";
import { fleetModule } from "./fleet/module";
import { lizardModule } from "./lizard/module";
import { setSandboxSettings } from "./settings";
import { spritesModule } from "./sprites/module";

afterEach(() => setSandboxSettings(null));

describe("provider safety and capabilities", () => {
  test("boat, lizard, sprites, and fleet declare expected capabilities", () => {
    expect(boatModule.capabilities.stopMode).toBe("native_resume");
    expect(lizardModule.capabilities.stopMode).toBe("native_resume");
    expect(spritesModule.capabilities.stopMode).toBe("native_resume");
    expect(fleetModule.capabilities.stopMode).toBe("native_resume");
    expect(lizardModule.capabilities.supportsMaxLifetime).toBe(true);
    expect(spritesModule.capabilities.supportsMaxLifetime).toBe(true);
    expect(fleetModule.capabilities.supportsMaxLifetime).toBe(true);
  });

  test("removeEnvironment returns false when no credentials are available instead of leaking remote snapshots", async () => {
    setSandboxSettings(null);
    expect(await boatModule.removeEnvironment("aven-project-1")).toBe(false);
    expect(await lizardModule.removeEnvironment("snap_123")).toBe(false);
    expect(await fleetModule.removeEnvironment("snap-123")).toBe(false);
  });

  test("fleetModule handles missing credentials/base safely on probe, remove, read, and stop without sandboxId", async () => {
    setSandboxSettings(null);
    expect(await fleetModule.probeSandbox?.("sbx-1")).toBe("unknown");
    expect(await fleetModule.removeSandbox("sbx-1")).toBe(false);
    expect(await fleetModule.readEnvironment("snap-1")).toBeNull();
    await fleetModule.stop({
      runtimeId: "rt-1",
      apiKey: "",
      runnerToken: "avrt_test_token_12345678901234567890",
      sandboxId: null,
      machineType: "default",
    });
  });

  test("sprites reports no environment, since a checkpoint cannot become a new computer", async () => {
    setSandboxSettings(null);
    expect(await spritesModule.saveEnvironment("aven-abc", "aven-project-1")).toMatchObject({
      status: "failed",
    });
    expect(await spritesModule.readEnvironment("aven-project-1")).toBeNull();
    expect(await spritesModule.removeEnvironment("aven-project-1")).toBe(true);
  });
});
