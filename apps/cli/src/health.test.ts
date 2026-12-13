import { afterEach, describe, expect, test } from "bun:test";

import { isHealthyResponse, portIsFree, resolveControlPlaneUrl, waitForHealthy } from "./health";

const fast = { intervalMs: 1, sleep: async () => {} };

describe("waitForHealthy", () => {
  test("is true once the URL answers with status ok JSON, ignoring HTML fallbacks and bad statuses", async () => {
    const answers = [
      () => Promise.reject(new Error("refused")),
      () => new Response("", { status: 503 }),
      () =>
        new Response("<!doctype html><html></html>", { headers: { "content-type": "text/html" } }),
      () => Response.json({ status: "ok" }),
    ];
    let calls = 0;
    const fetchFn = async () => answers[calls++]!();
    expect(await waitForHealthy("http://x/health", { ...fast, fetchFn })).toBe(true);
    expect(calls).toBe(4);
  });

  test("rejects non-JSON or wrong-status bodies", async () => {
    expect(await isHealthyResponse(new Response("ok"))).toBe(false);
    expect(await isHealthyResponse(Response.json({ status: "degraded" }))).toBe(false);
    expect(await isHealthyResponse(Response.json({ status: "ok" }))).toBe(true);
  });

  test("gives up when the time is out", async () => {
    const fetchFn = () => Promise.reject(new Error("refused"));
    expect(await waitForHealthy("http://x/health", { ...fast, timeoutMs: 5, fetchFn })).toBe(false);
  });
});

describe("resolveControlPlaneUrl", () => {
  test("keeps a URL whose /health answers directly", async () => {
    const fetchFn = async (input: string) =>
      input === "https://aven.example.com/api/health"
        ? Response.json({ status: "ok" })
        : new Response("not found", { status: 404 });
    expect(await resolveControlPlaneUrl("https://aven.example.com/api/", fetchFn)).toEqual({
      url: "https://aven.example.com/api",
      adjusted: false,
    });
  });

  test("appends /api when the bare site serves HTML and /api/health answers", async () => {
    const fetchFn = async (input: string) => {
      if (input === "https://aven.example.com/api/health") return Response.json({ status: "ok" });

      return new Response("<html>spa</html>", { headers: { "content-type": "text/html" } });
    };
    expect(await resolveControlPlaneUrl("https://aven.example.com", fetchFn)).toEqual({
      url: "https://aven.example.com/api",
      adjusted: true,
    });
  });

  test("returns undefined when neither path answers as a control plane", async () => {
    const seen: string[] = [];
    const fetchFn = async (input: string) => {
      seen.push(input);
      return new Response("<html>spa</html>", {
        headers: { "content-type": "text/html" },
      });
    };
    expect(await resolveControlPlaneUrl("https://aven.example.com", fetchFn)).toBeUndefined();
    expect(seen).toEqual([
      "https://aven.example.com/health",
      "https://aven.example.com/api/health",
    ]);

    seen.length = 0;
    expect(await resolveControlPlaneUrl("https://aven.example.com/api", fetchFn)).toBeUndefined();
    expect(seen).toEqual(["https://aven.example.com/api/health"]);
  });
});

test("portIsFree sees a port that is taken", () => {
  const taken = Bun.listen({ hostname: "0.0.0.0", port: 0, socket: { data() {} } });
  expect(portIsFree(taken.port)).toBe(false);
  const { port } = taken;
  taken.stop(true);
  expect(portIsFree(port)).toBe(true);
});

describe("portIsFree when the probe cannot bind", () => {
  const failing = (code: string) => () => {
    throw Object.assign(new Error(code), { code });
  };

  test("a port the person may not bind is not taken, as Docker binds it as root", () => {
    expect(portIsFree(80, failing("EACCES"))).toBe(true);
  });

  test("a port that is in use is taken", () => {
    expect(portIsFree(80, failing("EADDRINUSE"))).toBe(false);
  });
});

describe("portIsFree and the addresses a port is held on", () => {
  const open: { stop(close?: boolean): void }[] = [];
  afterEach(() => {
    for (const socket of open.splice(0)) socket.stop(true);
  });
  const listenOn = (hostname: string) => {
    const socket = Bun.listen({ hostname, port: 0, socket: { data() {} } });
    open.push(socket);
    return socket.port;
  };

  test("a port only loopback is bound on is taken, as another Aven's API port is", () => {
    expect(portIsFree(listenOn("127.0.0.1"))).toBe(false);
  });
});
