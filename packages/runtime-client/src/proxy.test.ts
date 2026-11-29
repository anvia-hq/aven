import { describe, expect, test } from "bun:test";

import { resolveWebSocketProxy } from "./proxy";

describe("resolveWebSocketProxy", () => {
  test("returns undefined when no proxy env is configured", () => {
    expect(
      resolveWebSocketProxy("wss://aven.example.com/api/runtimes/connect", {}),
    ).toBeUndefined();
    expect(resolveWebSocketProxy("ws://192.168.1.10:8000/runtimes/connect", {})).toBeUndefined();
  });

  test("resolves HTTPS_PROXY for wss and HTTP_PROXY for ws", () => {
    const env = {
      HTTP_PROXY: "http://127.0.0.1:18080",
      HTTPS_PROXY: "http://127.0.0.1:18443",
    };

    expect(resolveWebSocketProxy("wss://aven.example.com/api/runtimes/connect", env)).toBe(
      "http://127.0.0.1:18443",
    );
    expect(resolveWebSocketProxy("ws://192.168.1.10:8000/runtimes/connect", env)).toBe(
      "http://127.0.0.1:18080",
    );
  });

  test("falls back to HTTP_PROXY for wss and supports lowercase env vars", () => {
    expect(
      resolveWebSocketProxy("wss://aven.example.com/api/runtimes/connect", {
        http_proxy: "http://127.0.0.1:18080",
      }),
    ).toBe("http://127.0.0.1:18080");
    expect(
      resolveWebSocketProxy("wss://aven.example.com/api/runtimes/connect", {
        https_proxy: "http://127.0.0.1:18443",
      }),
    ).toBe("http://127.0.0.1:18443");
  });

  test("honors NO_PROXY exact hosts, subdomains, ports, and wildcard", () => {
    const base = {
      HTTP_PROXY: "http://127.0.0.1:18080",
      HTTPS_PROXY: "http://127.0.0.1:18080",
    };

    expect(
      resolveWebSocketProxy("ws://127.0.0.1:8000/runtimes/connect", {
        ...base,
        NO_PROXY: "localhost,127.0.0.1",
      }),
    ).toBeUndefined();
    expect(
      resolveWebSocketProxy("wss://api.internal.local/runtimes/connect", {
        ...base,
        NO_PROXY: ".internal.local",
      }),
    ).toBeUndefined();
    expect(
      resolveWebSocketProxy("ws://10.0.0.5:8000/runtimes/connect", {
        ...base,
        NO_PROXY: "10.0.0.5:9000",
      }),
    ).toBe("http://127.0.0.1:18080");
    expect(
      resolveWebSocketProxy("ws://10.0.0.5:8000/runtimes/connect", {
        ...base,
        NO_PROXY: "10.0.0.5:8000",
      }),
    ).toBeUndefined();
    expect(
      resolveWebSocketProxy("wss://aven.example.com/api/runtimes/connect", {
        ...base,
        no_proxy: "*",
      }),
    ).toBeUndefined();
  });

  test("returns undefined for malformed urls", () => {
    expect(
      resolveWebSocketProxy("not-a-url", { HTTPS_PROXY: "http://127.0.0.1:18080" }),
    ).toBeUndefined();
  });
});
