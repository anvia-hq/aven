import { describe, expect, test } from "bun:test";

import { FleetApiError, FleetClient } from "./client";

const encoder = new TextEncoder();

const asBytes = (text: string) => [...encoder.encode(text)];

type RecordedRequest = {
  method: string;
  url: string;
  headers: Record<string, string>;
  body: unknown;
};

function urlOf(input: string | URL | Request) {
  if (typeof input === "string") return input;

  if (input instanceof URL) return input.href;

  return input.url;
}

function makeFetch(handler: (req: RecordedRequest) => Response | Promise<Response>) {
  const calls: RecordedRequest[] = [];
  const fetchFn = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = urlOf(input);
    const headers: Record<string, string> = {};

    if (init?.headers && !(init.headers instanceof Headers) && !Array.isArray(init.headers)) {
      for (const [k, v] of Object.entries(init.headers)) headers[k.toLowerCase()] = String(v);
    }

    const body = typeof init?.body === "string" ? JSON.parse(init.body) : undefined;
    const req: RecordedRequest = {
      method: init?.method ?? "GET",
      url,
      headers,
      body,
    };
    calls.push(req);
    return handler(req);
  }) as typeof fetch;

  return { fetchFn, calls };
}

describe("FleetClient", () => {
  test("sends bearer token, owner header, and unrestricted egress on create and fork", async () => {
    const { fetchFn, calls } = makeFetch((req) => {
      if (req.url.endsWith("/v1/sandboxes")) {
        return Response.json({ id: "sbx-abc123", state: "running" }, { status: 201 });
      }

      return Response.json({ id: "sbx-fork456", state: "running" }, { status: 201 });
    });

    const client = new FleetClient(fetchFn, "https://fleet.test/v1/", "aven-ci");
    const created = await client.createSandbox("tok_abc", {
      machineType: "default",
      resources: { vcpus: 6, memoryMib: 12288, diskMib: 61440 },
      image: "ubuntu:24.04",
      ttlSeconds: 3600,
    });
    expect(created).toEqual({ id: "sbx-abc123", state: "running" });

    const forked = await client.forkSnapshot("tok_abc", "snap-123", {
      machineType: "large",
      resources: { vcpus: 8, memoryMib: 16384, diskMib: 81920 },
      ttlSeconds: 1800,
    });
    expect(forked).toEqual({ id: "sbx-fork456", state: "running" });

    expect(calls[0]).toMatchObject({
      method: "POST",
      url: "https://fleet.test/v1/sandboxes",
      headers: {
        authorization: "Bearer tok_abc",
        "x-fleet-owner": "aven-ci",
      },
      body: {
        image: "ubuntu:24.04",
        limits: { vcpus: 6, memory_mib: 12288, disk_mib: 61440 },
        egress: { mode: "unrestricted" },
        ttl_ms: 3_600_000,
        idle_timeout_ms: 3_600_000,
      },
    });
    expect(calls[1]).toMatchObject({
      method: "POST",
      url: "https://fleet.test/v1/snapshots/snap-123/fork",
      body: {
        limits: { vcpus: 8, memory_mib: 16384, disk_mib: 81920 },
        egress: { mode: "unrestricted" },
        ttl_ms: 1_800_000,
        idle_timeout_ms: 1_800_000,
      },
    });
  });

  test("starts, stops, extends lease with disabled idle reap, and destroys with force", async () => {
    const { fetchFn, calls } = makeFetch((req) => {
      if (req.method === "DELETE") {
        return Response.json({ sandbox_id: "sbx-1", destroyed: true });
      }

      const state = req.url.endsWith("/stop") ? "stopped" : "running";
      return Response.json({ id: "sbx-1", state });
    });

    const client = new FleetClient(fetchFn, "https://fleet.test", "aven");
    expect(await client.start("tok", "sbx-1")).toEqual({ id: "sbx-1", state: "running" });
    expect(await client.stop("tok", "sbx-1")).toEqual({ id: "sbx-1", state: "stopped" });
    expect(await client.extend("tok", "sbx-1", 7200)).toEqual({ id: "sbx-1", state: "running" });
    await client.destroy("tok", "sbx-1");

    expect(calls.map((c) => `${c.method} ${c.url}`)).toEqual([
      "POST https://fleet.test/v1/sandboxes/sbx-1/start",
      "POST https://fleet.test/v1/sandboxes/sbx-1/stop",
      "PATCH https://fleet.test/v1/sandboxes/sbx-1",
      "DELETE https://fleet.test/v1/sandboxes/sbx-1?force=true",
    ]);
    expect(calls[2]?.body).toEqual({
      ttl_ms: 7_200_000,
      idle_timeout_ms: null,
      touch: true,
    });
  });

  test("decodes byte-array stdout/stderr from exec and fails on non-zero exit or timeout", async () => {
    let mode: "ok" | "fail" | "timeout" = "ok";
    const { fetchFn } = makeFetch(() => {
      if (mode === "ok") {
        return Response.json({
          exit_code: 0,
          stdout: asBytes("hello"),
          stderr: [],
          duration_ms: 12,
          timed_out: false,
        });
      }

      if (mode === "fail") {
        return Response.json({
          exit_code: 1,
          stdout: [],
          stderr: asBytes("bad token avrt_secret123"),
          duration_ms: 5,
          timed_out: false,
        });
      }

      return Response.json({
        exit_code: 124,
        stdout: [],
        stderr: [],
        duration_ms: 1000,
        timed_out: true,
      });
    });

    const client = new FleetClient(fetchFn, "https://fleet.test", "aven");
    const ok = await client.exec("tok", "sbx-1", ["/bin/sh", "-c", "echo hi"], {
      env: { AVEN_URL: "https://aven.test/api" },
      timeoutMs: 30_000,
    });
    expect(ok).toEqual({ stdout: "hello", stderr: "", exitCode: 0, timedOut: false });

    mode = "fail";
    await expect(client.exec("tok", "sbx-1", ["false"])).rejects.toThrow("bad token avrt_…");

    mode = "timeout";
    await expect(client.exec("tok", "sbx-1", ["sleep", "99"])).rejects.toThrow("timed out");
  });

  test("saves, reads, and deletes disk-only snapshots", async () => {
    const { fetchFn, calls } = makeFetch((req) => {
      if (req.method === "DELETE") {
        return Response.json({ snapshot_id: "snap-abc", deleted: true });
      }

      return Response.json({ id: "snap-abc" }, { status: req.method === "POST" ? 201 : 200 });
    });

    const client = new FleetClient(fetchFn, "https://fleet.test", "aven");
    expect(await client.saveSnapshot("tok", "sbx-1")).toEqual({
      name: "snap-abc",
      status: "ready",
      error: null,
    });
    expect(await client.getSnapshot("tok", "snap-abc")).toEqual({
      name: "snap-abc",
      status: "ready",
      error: null,
    });
    await client.deleteSnapshot("tok", "snap-abc");

    expect(calls[0]?.body).toEqual({ include_memory: false });
    expect(calls.map((c) => `${c.method} ${c.url}`)).toEqual([
      "POST https://fleet.test/v1/sandboxes/sbx-1/snapshots",
      "GET https://fleet.test/v1/snapshots/snap-abc",
      "DELETE https://fleet.test/v1/snapshots/snap-abc",
    ]);
  });

  test("rejects invalid ids and maps Fleet HTTP errors", async () => {
    const { fetchFn } = makeFetch(() =>
      Response.json(
        { code: "image_not_found", error: "image 'ubuntu:24.04' has not been pulled" },
        { status: 404 },
      ),
    );
    const client = new FleetClient(fetchFn, "https://fleet.test", "aven");

    await expect(client.getSandbox("tok", "../escape")).rejects.toThrow("not usable");
    await expect(client.getSnapshot("tok", "../escape")).rejects.toThrow("not usable");

    try {
      await client.createSandbox("tok", { machineType: "default" });
      expect.unreachable("should have thrown");
    } catch (error) {
      expect(error).toBeInstanceOf(FleetApiError);
      expect((error as FleetApiError).status).toBe(404);
      expect((error as FleetApiError).code).toBe("image_not_found");
      expect((error as FleetApiError).message).toContain("has not been pulled");
    }
  });

  test("rejects non-JSON 200 responses so misconfigured proxies cannot spoof delete success", async () => {
    const { fetchFn } = makeFetch(
      () =>
        new Response("<html>ok</html>", { status: 200, headers: { "content-type": "text/html" } }),
    );
    const client = new FleetClient(fetchFn, "https://fleet.test", "aven");

    await expect(client.destroy("tok_secret_value", "sbx-1")).rejects.toThrow("not JSON");
    await expect(client.deleteSnapshot("tok_secret_value", "snap-1")).rejects.toThrow("not JSON");
  });
});
