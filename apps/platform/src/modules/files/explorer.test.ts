import { describe, expect, test } from "bun:test";

import { INITIAL_EXPLORER, withFileOpen } from "./explorer";

describe("withFileOpen", () => {
  test("adds a file as a tab once and makes it the active one", () => {
    const first = withFileOpen(INITIAL_EXPLORER, "src/a.ts");
    const second = withFileOpen(first, "src/b.ts");
    const again = withFileOpen(second, "src/a.ts");

    expect(second.open).toEqual(["src/a.ts", "src/b.ts"]);
    expect(again.open).toEqual(["src/a.ts", "src/b.ts"]);
    expect(again.active).toBe("src/a.ts");
  });

  test("keeps the expanded folders and the tree setting", () => {
    const state = { ...INITIAL_EXPLORER, expanded: ["src"], treeShown: false };

    expect(withFileOpen(state, "src/a.ts")).toMatchObject({ expanded: ["src"], treeShown: false });
  });
});
