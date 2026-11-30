import { describe, expect, test } from "bun:test";

import { isRelease } from "./release";

describe("isRelease", () => {
  test("accepts dotted numeric release versions", () => {
    expect(isRelease("0.12.11")).toBe(true);
    expect(isRelease("1.0.0")).toBe(true);
    expect(isRelease("12.345.6789")).toBe(true);
  });

  test("rejects missing, prefixed, prerelease, and shell-metacharacter values", () => {
    expect(isRelease(undefined)).toBe(false);
    expect(isRelease("")).toBe(false);
    expect(isRelease("v0.12.11")).toBe(false);
    expect(isRelease("0.12.11-rc.1")).toBe(false);
    expect(isRelease("0.12")).toBe(false);
    expect(isRelease("1.2.3; id")).toBe(false);
    expect(isRelease("1.2.3\nAVEN_URL=evil")).toBe(false);
    expect(isRelease("$(whoami)")).toBe(false);
  });
});
