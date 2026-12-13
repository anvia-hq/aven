import { describe, expect, test } from "bun:test";

import { effectiveCompactAfterTokens } from "./messages";

describe("effectiveCompactAfterTokens", () => {
  test("maps the user's auto, custom, and disabled compaction preferences", () => {
    expect(effectiveCompactAfterTokens({ mode: "auto", afterTokens: null })).toBeUndefined();
    expect(effectiveCompactAfterTokens({ mode: "custom", afterTokens: 40_000 })).toBe(40_000);
    expect(effectiveCompactAfterTokens({ mode: "disabled", afterTokens: null })).toBeNull();
  });
});
