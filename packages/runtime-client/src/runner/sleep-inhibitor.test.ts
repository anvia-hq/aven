import { describe, expect, test } from "bun:test";

import { createSleepInhibitor } from "./sleep-inhibitor";

describe("createSleepInhibitor", () => {
  test("spawns caffeinate on darwin while busy, stops when idle, and stays idempotent", () => {
    const spawned: string[][] = [];
    let kills = 0;
    const inhibitor = createSleepInhibitor({
      enabled: true,
      platform: "darwin",
      pid: 4242,
      spawn: (argv) => {
        spawned.push(argv);
        return {
          kill() {
            kills += 1;
          },
        };
      },
    });

    inhibitor.setBusy(true);
    inhibitor.setBusy(true);
    expect(spawned).toEqual([["/usr/bin/caffeinate", "-i", "-w", "4242"]]);
    expect(kills).toBe(0);

    inhibitor.setBusy(false);
    inhibitor.setBusy(false);
    expect(kills).toBe(1);

    inhibitor.setBusy(true);
    inhibitor.close();
    expect(spawned).toHaveLength(2);
    expect(kills).toBe(2);
  });

  test("does nothing on non-darwin platforms or when disabled", () => {
    let calls = 0;
    const spawn = () => {
      calls += 1;
      return { kill() {} };
    };

    const linux = createSleepInhibitor({ enabled: true, platform: "linux", spawn });
    linux.setBusy(true);
    linux.close();

    const off = createSleepInhibitor({ enabled: false, platform: "darwin", spawn });
    off.setBusy(true);
    off.close();

    expect(calls).toBe(0);
  });
});
