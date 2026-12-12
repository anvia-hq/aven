import { beforeEach, describe, expect, test } from "bun:test";

import { createEditTool } from "./edit";
import type { EditableFiles } from "./types";

let files: Map<string, string>;
let edit: ReturnType<typeof createEditTool>;

beforeEach(() => {
  files = new Map();
  const workspace: EditableFiles = {
    workdir: "/workspace",
    readTextFile: async ({ path }) => {
      const text = files.get(path);

      if (text === undefined) throw new Error(`File not found: ${path}`);

      return text;
    },
    writeTextFile: async ({ path, text }) => void files.set(path, text),
  };
  edit = createEditTool(workspace);
});

describe("edit", () => {
  test("replaces a unique string and reports the edited line range and context", async () => {
    files.set("a.txt", "one two three");
    const out = await edit.call({ path: "a.txt", oldString: "two", newString: "2" });
    expect(out).toBe("Edited a.txt (line 1): 1 replacement(s)\n1: one 2 three");
    expect(files.get("a.txt")).toBe("one 2 three");
  });

  test("an absolute path inside the workspace names the same file", async () => {
    files.set("src/a.txt", "x");
    await edit.call({ path: "/workspace/src/a.txt", oldString: "x", newString: "y" });
    expect(files.get("src/a.txt")).toBe("y");
  });

  test("refuses a path that leaves the workspace", async () => {
    await expect(
      edit.call({ path: "../etc/passwd", oldString: "a", newString: "b" }),
    ).rejects.toThrow("inside the workspace");
    await expect(
      edit.call({ path: "/etc/passwd", oldString: "a", newString: "b" }),
    ).rejects.toThrow("inside the workspace");
  });

  test("refuses text that is missing, ambiguous or unchanged with diagnostic hints", async () => {
    files.set("a.txt", "alpha\nx\nbeta\nx\n");
    await expect(edit.call({ path: "a.txt", oldString: "y", newString: "z" })).rejects.toThrow(
      "not found",
    );
    await expect(edit.call({ path: "a.txt", oldString: "x", newString: "z" })).rejects.toThrow(
      "matches 2 places in a.txt (lines 2, 4)",
    );
    await expect(edit.call({ path: "a.txt", oldString: "x", newString: "x" })).rejects.toThrow(
      "identical",
    );
    await expect(edit.call({ path: "a.txt", oldString: "", newString: "z" })).rejects.toThrow(
      "must not be empty",
    );
    files.set("crlf.txt", "line one\r\nline two\r\n");
    await expect(
      edit.call({ path: "crlf.txt", oldString: "line one\nline two", newString: "ok" }),
    ).rejects.toThrow("file uses CRLF");
    expect(files.get("a.txt")).toBe("alpha\nx\nbeta\nx\n");
  });

  test("replaceAll changes every occurrence, and `$` in the text is literal", async () => {
    files.set("a.txt", "x x");
    expect(
      await edit.call({ path: "a.txt", oldString: "x", newString: "$&", replaceAll: true }),
    ).toBe("Edited a.txt: 2 replacement(s) at lines 1, 1");
    expect(files.get("a.txt")).toBe("$& $&");
  });

  test("a file that does not exist is reported, not created", async () => {
    await expect(edit.call({ path: "nope.txt", oldString: "a", newString: "b" })).rejects.toThrow(
      "File not found",
    );
    expect(files.has("nope.txt")).toBe(false);
  });

  test("reports exact line range without phantom trailing blank line when editing a line ending with newline", async () => {
    files.set("a.ts", "first\nsecond\n");
    const out = await edit.call({
      path: "a.ts",
      oldString: "second\n",
      newString: "updated\n",
    });

    expect(out).toBe("Edited a.ts (line 2): 1 replacement(s)\n1: first\n2: updated");
  });
});
