import { afterEach, describe, expect, test } from "bun:test";

import { setSandboxSettings } from "../settings";
import {
  fleetApiBase,
  fleetApiKey,
  fleetAutoStopSeconds,
  fleetConfigured,
  fleetImage,
  fleetLimitsOf,
  fleetOwner,
  fleetRelease,
  fleetRunnerUrl,
} from "./config";

const envKeys = ["AVEN_FLEET_OWNER", "AVEN_FLEET_IMAGE", "AVEN_FLEET_AUTO_STOP_SECONDS"] as const;
const savedEnv: Record<string, string | undefined> = {};

for (const key of envKeys) savedEnv[key] = process.env[key];

afterEach(() => {
  setSandboxSettings(null);

  for (const key of envKeys) {
    if (savedEnv[key] === undefined) delete process.env[key];
    else process.env[key] = savedEnv[key];
  }
});

describe("fleet config", () => {
  test("requires both base url and api token to be ready", () => {
    expect(fleetConfigured()).toBe(false);
    expect(fleetApiKey()).toBeNull();

    setSandboxSettings({
      provider: "fleet",
      base: "",
      apiKey: "tok_secret",
      runnerUrl: "",
    });
    expect(fleetConfigured()).toBe(false);

    setSandboxSettings({
      provider: "fleet",
      base: "https://fleet.example.com",
      apiKey: "",
      runnerUrl: "",
    });
    expect(fleetConfigured()).toBe(false);

    setSandboxSettings({
      provider: "fleet",
      base: "https://fleet.example.com/v1/",
      apiKey: "tok_secret",
      runnerUrl: "",
    });
    expect(fleetConfigured()).toBe(true);
    expect(fleetApiKey()).toBe("tok_secret");
    expect(fleetApiBase()).toBe("https://fleet.example.com");
  });

  test("rejects missing or non-http base urls", () => {
    expect(() => fleetApiBase("")).toThrow("not set");
    expect(() => fleetApiBase("ftp://fleet.example.com")).toThrow("http or https");
    expect(() => fleetApiBase("not-a-url")).toThrow("http or https");
    expect(fleetApiBase("http://192.168.1.10:7777/")).toBe("http://192.168.1.10:7777");
  });

  test("maps machine types to resource limits with 60 GB default disk and honors custom resources", () => {
    expect(fleetLimitsOf("small")).toMatchObject({
      vcpus: 2,
      memory_mib: 2048,
      disk_mib: 61440,
    });
    expect(fleetLimitsOf("default")).toMatchObject({
      vcpus: 4,
      memory_mib: 4096,
      disk_mib: 61440,
    });
    expect(fleetLimitsOf("large")).toMatchObject({
      vcpus: 4,
      memory_mib: 8192,
      disk_mib: 61440,
    });
    expect(fleetLimitsOf("xlarge")).toMatchObject({
      vcpus: 8,
      memory_mib: 16384,
      disk_mib: 61440,
    });
    expect(
      fleetLimitsOf("default", { vcpus: 12, memoryMib: 24576, diskMib: 102400 }),
    ).toMatchObject({
      vcpus: 12,
      memory_mib: 24576,
      disk_mib: 102400,
    });
  });

  test("reads owner, image, auto-stop, release, and runner url", () => {
    delete process.env.AVEN_FLEET_OWNER;
    delete process.env.AVEN_FLEET_IMAGE;
    delete process.env.AVEN_FLEET_AUTO_STOP_SECONDS;

    expect(fleetOwner()).toBe("aven");
    expect(fleetImage()).toBeUndefined();
    expect(fleetAutoStopSeconds()).toBe(7200);

    process.env.AVEN_FLEET_OWNER = "aven-prod";
    process.env.AVEN_FLEET_IMAGE = "ubuntu:24.04";
    process.env.AVEN_FLEET_AUTO_STOP_SECONDS = "900";
    expect(fleetOwner()).toBe("aven-prod");
    expect(fleetImage()).toBe("ubuntu:24.04");
    expect(fleetAutoStopSeconds()).toBe(900);

    process.env.AVEN_FLEET_AUTO_STOP_SECONDS = "10";
    expect(fleetAutoStopSeconds()).toBe(7200);

    expect(fleetRelease("0.12.12")).toBe("0.12.12");
    expect(fleetRelease("dev")).toBeUndefined();

    expect(fleetRunnerUrl({ BETTER_AUTH_URL: "https://aven.example.com/" }, "")).toBe(
      "https://aven.example.com/api",
    );
    expect(fleetRunnerUrl({}, "http://100.64.0.1:8000/")).toBe("http://100.64.0.1:8000");
    expect(() => fleetRunnerUrl({}, "ws://100.64.0.1:8000")).toThrow("http or https");
  });
});
