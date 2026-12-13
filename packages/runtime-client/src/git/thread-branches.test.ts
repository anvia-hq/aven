import { describe, expect, test } from "bun:test";

import { threadBranchFamily } from "./thread-branches";

describe("threadBranchFamily", () => {
  test("extracts family for default and custom prefixes with optional slugs", () => {
    expect(threadBranchFamily("aven/deadbeef")).toBe("aven/deadbeef");
    expect(threadBranchFamily("aven/deadbeef-fix-login")).toBe("aven/deadbeef");
    expect(threadBranchFamily("feat/indra/deadbeef")).toBe("feat/indra/deadbeef");
    expect(threadBranchFamily("feat/indra/deadbeef-docs")).toBe("feat/indra/deadbeef");
  });

  test("does not match unrelated branches with an 8-hex intermediate segment", () => {
    expect(threadBranchFamily("release/deadbeef-rc1/hotfix")).toBeNull();
    expect(threadBranchFamily("main")).toBeNull();
    expect(threadBranchFamily("aven/nothex")).toBeNull();
  });
});
