import { describe, expect, test } from "bun:test";

import { FleetClient } from "./client";
import { wakeFleetSandbox } from "./wake";
import type { SandboxClock, SandboxRecord } from "../types";

function fakeClock(): SandboxClock {
  let now = 0;
  return {
    now: () => now,
    sleep: async (ms) => {
      now += ms;
    },
  };
}

function record(overrides: Partial<SandboxRecord> = {}): SandboxRecord {
  return {
    runtimeId: "rt-1",
    apiKey: "tok_test",
    runnerToken: "avrt_test_token_12345678901234567890",
    sandboxId: null,
    machineType: "default",
    ...overrides,
  };
}

function clientWith(
  handler: (method: string, path: string, body: unknown) => Response | Promise<Response>,
) {
  const fetchFn = (async (input: string | URL | Request, init?: RequestInit) => {
    let raw: string;

    if (typeof input === "string") raw = input;
    else if (input instanceof URL) raw = input.href;
    else raw = input.url;

    const url = new URL(raw);
    const body = typeof init?.body === "string" ? JSON.parse(init.body) : undefined;
    return handler(init?.method ?? "GET", url.pathname, body);
  }) as typeof fetch;

  return new FleetClient(fetchFn, "https://fleet.test", "aven");
}

describe("wakeFleetSandbox", () => {
  test("creates a sandbox, disables idle reap via extend, boots runner via exec, and waits for connection", async () => {
    const events: string[] = [];
    let connected = false;
    const saved: string[] = [];

    const client = clientWith((method, path, body) => {
      if (method === "POST" && path === "/v1/sandboxes") {
        events.push("create");
        return Response.json({ id: "sbx-new", state: "running" }, { status: 201 });
      }

      if (method === "GET" && path === "/v1/sandboxes/sbx-new") {
        events.push("get:sbx-new");
        return Response.json({ id: "sbx-new", state: "running" });
      }

      if (method === "PATCH" && path === "/v1/sandboxes/sbx-new") {
        events.push("extend:sbx-new");
        return Response.json({ id: "sbx-new", state: "running" });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-new/exec") {
        const env = (body as { env?: Record<string, string> } | undefined)?.env;
        events.push(`exec:sbx-new:${env?.AVEN_URL}`);
        connected = true;
        return Response.json({
          exit_code: 0,
          stdout: [],
          stderr: [],
          duration_ms: 1,
          timed_out: false,
        });
      }

      return new Response("not found", { status: 404 });
    });

    const result = await wakeFleetSandbox({
      record: record(),
      client,
      runnerUrl: "https://aven.test/api",
      autoStopSeconds: 3600,
      saveSandboxId: async (id) => {
        saved.push(id);
      },
      connected: () => connected,
      clock: fakeClock(),
    });

    expect(result).toEqual({ started: true });
    expect(saved).toEqual(["sbx-new"]);
    expect(events).toEqual([
      "create",
      "get:sbx-new",
      "extend:sbx-new",
      "exec:sbx-new:https://aven.test/api",
    ]);
  });

  test("starts a stopped sandbox in place and extends lease before booting", async () => {
    let state = "stopped";
    let connected = false;
    let forgot = false;
    const events: string[] = [];

    const client = clientWith((method, path) => {
      if (method === "GET" && path === "/v1/sandboxes/sbx-stopped") {
        return Response.json({ id: "sbx-stopped", state });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-stopped/start") {
        events.push("start:sbx-stopped");
        state = "running";
        return Response.json({ id: "sbx-stopped", state });
      }

      if (method === "PATCH" && path === "/v1/sandboxes/sbx-stopped") {
        events.push("extend:sbx-stopped");
        return Response.json({ id: "sbx-stopped", state });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-stopped/exec") {
        events.push("exec:sbx-stopped");
        connected = true;
        return Response.json({
          exit_code: 0,
          stdout: [],
          stderr: [],
          duration_ms: 1,
          timed_out: false,
        });
      }

      return new Response("not found", { status: 404 });
    });

    const result = await wakeFleetSandbox({
      record: record({ sandboxId: "sbx-stopped" }),
      client,
      runnerUrl: "https://aven.test/api",
      autoStopSeconds: 3600,
      saveSandboxId: async () => undefined,
      connected: () => connected,
      forget: () => {
        forgot = true;
      },
      clock: fakeClock(),
    });

    expect(result).toEqual({ started: true });
    expect(forgot).toBe(true);
    expect(events).toEqual(["start:sbx-stopped", "extend:sbx-stopped", "exec:sbx-stopped"]);
  });

  test("forks from environment snapshot and clears stale journal, falling back to create on 404", async () => {
    const events: string[] = [];
    let connected = false;

    const client = clientWith((method, path, body) => {
      if (method === "POST" && path === "/v1/snapshots/snap-env1/fork") {
        events.push("fork:snap-env1");
        return Response.json({ id: "sbx-fork", state: "running" }, { status: 201 });
      }

      if (method === "GET" && path === "/v1/sandboxes/sbx-fork") {
        return Response.json({ id: "sbx-fork", state: "running" });
      }

      if (method === "PATCH" && path === "/v1/sandboxes/sbx-fork") {
        events.push("extend:sbx-fork");
        return Response.json({ id: "sbx-fork", state: "running" });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-fork/exec") {
        const command = (body as { command?: string[] } | undefined)?.command ?? [];
        const isJournal = command[2]?.includes("runs.db");
        events.push(isJournal ? "fresh:sbx-fork" : "boot:sbx-fork");

        if (!isJournal) connected = true;

        return Response.json({
          exit_code: 0,
          stdout: [],
          stderr: [],
          duration_ms: 1,
          timed_out: false,
        });
      }

      return new Response("not found", { status: 404 });
    });

    await wakeFleetSandbox({
      record: record({ environment: "snap-env1" }),
      client,
      runnerUrl: "https://aven.test/api",
      saveSandboxId: async () => undefined,
      connected: () => connected,
      clock: fakeClock(),
    });

    expect(events).toEqual([
      "fork:snap-env1",
      "extend:sbx-fork",
      "fresh:sbx-fork",
      "boot:sbx-fork",
    ]);

    const fallbackEvents: string[] = [];
    let fallbackConnected = false;
    const missingClient = clientWith((method, path) => {
      if (method === "POST" && path === "/v1/snapshots/snap-missing/fork") {
        fallbackEvents.push("fork:404");
        return Response.json(
          { code: "snapshot_not_found", error: "snapshot not found" },
          { status: 404 },
        );
      }

      if (method === "POST" && path === "/v1/sandboxes") {
        fallbackEvents.push("create");
        return Response.json({ id: "sbx-fresh", state: "running" }, { status: 201 });
      }

      if (method === "GET" || method === "PATCH") {
        return Response.json({ id: "sbx-fresh", state: "running" });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-fresh/exec") {
        fallbackEvents.push("boot");
        fallbackConnected = true;
        return Response.json({
          exit_code: 0,
          stdout: [],
          stderr: [],
          duration_ms: 1,
          timed_out: false,
        });
      }

      return new Response("not found", { status: 404 });
    });

    await wakeFleetSandbox({
      record: record({ environment: "snap-missing" }),
      client: missingClient,
      runnerUrl: "https://aven.test/api",
      saveSandboxId: async () => undefined,
      connected: () => fallbackConnected,
      clock: fakeClock(),
    });

    expect(fallbackEvents).toEqual(["fork:404", "create", "boot"]);
  });

  test("recreates sandbox when start transitions to failed instead of calling extend on failed state", async () => {
    let state = "stopped";
    let connected = false;
    const events: string[] = [];

    const client = clientWith((method, path) => {
      if (method === "GET" && path === "/v1/sandboxes/sbx-bad") {
        return Response.json({ id: "sbx-bad", state });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-bad/start") {
        events.push("start:sbx-bad");
        state = "failed";
        return Response.json({ id: "sbx-bad", state });
      }

      if (method === "PATCH" && path === "/v1/sandboxes/sbx-bad") {
        events.push("extend:sbx-bad");
        return Response.json(
          { code: "invalid_state", error: "cannot extend failed" },
          { status: 409 },
        );
      }

      if (method === "POST" && path === "/v1/sandboxes") {
        events.push("create");
        return Response.json({ id: "sbx-good", state: "running" }, { status: 201 });
      }

      if (method === "GET" && path === "/v1/sandboxes/sbx-good") {
        return Response.json({ id: "sbx-good", state: "running" });
      }

      if (method === "PATCH" && path === "/v1/sandboxes/sbx-good") {
        events.push("extend:sbx-good");
        return Response.json({ id: "sbx-good", state: "running" });
      }

      if (method === "POST" && path === "/v1/sandboxes/sbx-good/exec") {
        events.push("boot:sbx-good");
        connected = true;
        return Response.json({
          exit_code: 0,
          stdout: [],
          stderr: [],
          duration_ms: 1,
          timed_out: false,
        });
      }

      return new Response("not found", { status: 404 });
    });

    await wakeFleetSandbox({
      record: record({ sandboxId: "sbx-bad" }),
      client,
      runnerUrl: "https://aven.test/api",
      saveSandboxId: async () => undefined,
      connected: () => connected,
      clock: fakeClock(),
    });

    expect(events).toEqual(["start:sbx-bad", "create", "extend:sbx-good", "boot:sbx-good"]);
  });
});
