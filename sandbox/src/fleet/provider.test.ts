import { describe, expect, test } from "bun:test";

import { FleetClient } from "./client";
import { createFleetProvider } from "./provider";
import type { SandboxClock, SandboxRecord, SandboxRunner } from "../types";

function fakeClock(): SandboxClock {
  let now = 0;
  return {
    now: () => now,
    sleep: async (ms) => {
      now += ms;
    },
  };
}

describe("createFleetProvider", () => {
  test("wakes a sandbox once under concurrent start calls, stops, and destroys", async () => {
    const runners = new Map<string, SandboxRunner>();
    const runner: SandboxRunner = {
      call: async () => undefined,
    };
    const requests: string[] = [];

    const fetchFn = (async (input: string | URL | Request, init?: RequestInit) => {
      let url: string;

      if (typeof input === "string") url = input;
      else if (input instanceof URL) url = input.href;
      else url = input.url;

      const method = init?.method ?? "GET";
      requests.push(`${method} ${url}`);

      if (method === "POST" && url.endsWith("/v1/sandboxes")) {
        return Response.json({ id: "sbx-99", state: "running" }, { status: 201 });
      }

      if (method === "POST" && url.endsWith("/exec")) {
        runners.set("rt-fleet", runner);
        return Response.json({
          exit_code: 0,
          stdout: [],
          stderr: [],
          duration_ms: 1,
          timed_out: false,
        });
      }

      if (method === "DELETE") {
        return Response.json({ sandbox_id: "sbx-99", destroyed: true });
      }

      return Response.json({
        id: "sbx-99",
        state: url.endsWith("/stop") ? "stopped" : "running",
      });
    }) as typeof fetch;

    const saved: string[] = [];
    const provider = createFleetProvider({
      hub: { get: (id) => runners.get(id) },
      record: async (): Promise<SandboxRecord> => ({
        runtimeId: "rt-fleet",
        apiKey: "tok_fleet",
        runnerToken: "avrt_test_token_12345678901234567890",
        sandboxId: saved.at(-1) ?? null,
        machineType: "default",
      }),
      saveSandboxId: async (_runtimeId, sandboxId) => {
        saved.push(sandboxId);
      },
      clock: fakeClock(),
      apiKey: () => "tok_fleet",
      client: () => new FleetClient(fetchFn, "https://fleet.test", "aven"),
      runnerUrl: () => "https://aven.test/api",
      image: () => undefined,
      release: () => undefined,
    });

    expect(provider.kind).toBe("fleet");

    const [a, b] = await Promise.all([
      provider.start({ runtimeId: "rt-fleet" }),
      provider.start({ runtimeId: "rt-fleet" }),
    ]);

    expect(a).toBe(runner);
    expect(b).toBe(runner);
    expect(saved).toEqual(["sbx-99"]);
    expect(requests.filter((r) => r === "POST https://fleet.test/v1/sandboxes")).toHaveLength(1);

    await provider.stop("rt-fleet");
    expect(requests).toContain("POST https://fleet.test/v1/sandboxes/sbx-99/stop");

    await provider.destroy("sbx-99");
    expect(requests).toContain("DELETE https://fleet.test/v1/sandboxes/sbx-99?force=true");
  });
});
