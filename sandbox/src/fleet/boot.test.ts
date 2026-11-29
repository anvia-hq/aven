import { describe, expect, test } from "bun:test";

import { FLEET_BOOT_COMMAND, fleetBootEnv } from "./boot";

describe("fleet boot", () => {
  test("passes runner url, token, dirs, and valid release through exec env", () => {
    expect(fleetBootEnv("https://aven.example.com/api", "avrt_1234567890", "0.12.12")).toEqual({
      AVEN_URL: "https://aven.example.com/api",
      AVEN_RUNTIME_TOKEN: "avrt_1234567890",
      AVEN_DIRS: "/workspace",
      AVEN_RELEASE: "0.12.12",
    });

    expect(
      fleetBootEnv("https://aven.example.com/api", "avrt_1234567890", "not-a-release"),
    ).toEqual({
      AVEN_URL: "https://aven.example.com/api",
      AVEN_RUNTIME_TOKEN: "avrt_1234567890",
      AVEN_DIRS: "/workspace",
    });
  });

  test("rejects whitespace or NUL in url or token", () => {
    expect(() => fleetBootEnv("https://aven.example.com/api bad", "avrt_123")).toThrow(
      "not usable",
    );
    expect(() => fleetBootEnv("https://aven.example.com/api", "avrt_123\0")).toThrow("not usable");
  });

  test("runs detached aven runner via /bin/sh", () => {
    expect(FLEET_BOOT_COMMAND[0]).toBe("/bin/sh");
    expect(FLEET_BOOT_COMMAND[1]).toBe("-c");
    expect(FLEET_BOOT_COMMAND[2]).toContain("setsid nohup aven runner run");
  });
});
