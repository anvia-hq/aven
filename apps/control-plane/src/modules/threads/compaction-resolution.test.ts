import { describe, expect, test } from "bun:test";

import { effectiveCompactAfterTokens } from "./messages";

describe("effectiveCompactAfterTokens", () => {
  test("falls back to the user's setting when the project inherits (compactionMode is null)", () => {
    expect(
      effectiveCompactAfterTokens(
        { compactionMode: null, compactionAfterTokens: null },
        { mode: "auto", afterTokens: null },
      ),
    ).toBeUndefined();
    expect(
      effectiveCompactAfterTokens(
        { compactionMode: null, compactionAfterTokens: null },
        { mode: "custom", afterTokens: 40_000 },
      ),
    ).toBe(40_000);
    expect(
      effectiveCompactAfterTokens(
        { compactionMode: null, compactionAfterTokens: null },
        { mode: "disabled", afterTokens: null },
      ),
    ).toBeNull();
  });

  test("project setting overrides the user's setting, including auto or disabled", () => {
    expect(
      effectiveCompactAfterTokens(
        { compactionMode: "disabled", compactionAfterTokens: null },
        { mode: "custom", afterTokens: 40_000 },
      ),
    ).toBeNull();
    expect(
      effectiveCompactAfterTokens(
        { compactionMode: "auto", compactionAfterTokens: null },
        { mode: "disabled", afterTokens: null },
      ),
    ).toBeUndefined();
    expect(
      effectiveCompactAfterTokens(
        { compactionMode: "custom", compactionAfterTokens: 25_000 },
        { mode: "auto", afterTokens: null },
      ),
    ).toBe(25_000);
  });
});
