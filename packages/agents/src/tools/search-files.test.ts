import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { localFiles } from "../testing/local-files";
import { createFindTool } from "./find";
import { createGlobTool } from "./glob";
import { createGrepTool } from "./grep";

let dir: string;

beforeAll(() => {
  dir = mkdtempSync(join(tmpdir(), "search-files-"));
  mkdirSync(join(dir, "src/deep"), { recursive: true });
  mkdirSync(join(dir, "node_modules/pkg"), { recursive: true });
  mkdirSync(join(dir, ".git"));
  writeFileSync(join(dir, "src/app.ts"), "export const Alpha = 1;\nexport const beta = 2;\n");
  writeFileSync(join(dir, "src/app.test.ts"), "import { Alpha } from './app';\n");
  writeFileSync(join(dir, "src/deep/util.ts"), "export function alpha() {}\n");
  writeFileSync(join(dir, "README.md"), "Alpha is documented here.\n");
  writeFileSync(join(dir, "node_modules/pkg/index.ts"), "Alpha in a dependency\n");
  writeFileSync(join(dir, ".git/config"), "Alpha in git\n");
  writeFileSync(join(dir, "blob.bin"), Buffer.from([0, 1, 2, 65, 108, 112, 104, 97, 0]));
});

afterAll(() => rmSync(dir, { recursive: true, force: true }));

const files = () => localFiles(dir);

describe("grep", () => {
  test("groups matching lines by file with line numbers, skipping dependencies, git and binaries", async () => {
    const output = await createGrepTool(files()).call({ pattern: "Alpha" });
    expect(output).toContain("README.md:\n  Line 1: Alpha is documented here.");
    expect(output).toContain("src/app.test.ts:\n  Line 1: import { Alpha } from './app';");
    expect(output).toContain("src/app.ts:\n  Line 1: export const Alpha = 1;");
    expect(output).not.toContain("node_modules");
    expect(output).not.toContain(".git");
    expect(output).not.toContain("blob.bin");
  });

  test("ignoreCase, include and path narrow the search", async () => {
    const output = await createGrepTool(files()).call({
      pattern: "alpha",
      ignoreCase: true,
      include: "*.ts",
      path: "src/deep",
    });
    expect(output).toBe("src/deep/util.ts:\n  Line 1: export function alpha() {}");
  });

  test("a fixed pattern is plain text, so regex characters do not need escaping", async () => {
    writeFileSync(join(dir, "regex.txt"), "a(b)*c\n");
    expect(
      await createGrepTool(files()).call({ pattern: "(b)*", fixed: true, path: "regex.txt" }),
    ).toBe("regex.txt:\n  Line 1: a(b)*c");
  });

  test("a pattern that starts with a dash is a pattern, not an option", async () => {
    writeFileSync(join(dir, "dash.txt"), "run --force now\n");
    expect(await createGrepTool(files()).call({ pattern: "--force", path: "dash.txt" })).toBe(
      "dash.txt:\n  Line 1: run --force now",
    );
  });

  test("says so when nothing matches", async () => {
    expect(await createGrepTool(files()).call({ pattern: "zzzzqqq" })).toBe("No matches.");
  });

  test("an invalid regular expression is an error, not an empty result", async () => {
    await expect(createGrepTool(files()).call({ pattern: "(" })).rejects.toThrow();
  });

  test("stops at maxResults and says how many lines were left out", async () => {
    writeFileSync(join(dir, "many.txt"), Array.from({ length: 10 }, () => "needle").join("\n"));
    const output = await createGrepTool(files()).call({
      pattern: "needle",
      path: "many.txt",
      maxResults: 3,
    });
    expect(output).toBe(
      [
        "many.txt:",
        "  Line 1: needle",
        "  Line 2: needle",
        "  Line 3: needle",
        "[7 more lines not shown; narrow the search]",
      ].join("\n"),
    );
  });

  test("cuts a very long line", async () => {
    writeFileSync(join(dir, "long.txt"), `needle${"x".repeat(1000)}\n`);
    const output = await createGrepTool(files()).call({ pattern: "needle", path: "long.txt" });
    expect(output.length).toBeLessThan(400);
    expect(output).toContain("[line cut]");
  });

  test("an absolute path inside the workspace names the same folder", async () => {
    const output = await createGrepTool(files()).call({
      pattern: "alpha",
      path: join(dir, "src/deep"),
    });
    expect(output).toBe("src/deep/util.ts:\n  Line 1: export function alpha() {}");
  });

  test("context lines containing colons and digits stay grouped under the real file", async () => {
    writeFileSync(
      join(dir, "my-log-1.txt"),
      "time 12:30:45\nneedle here\nport 127.0.0.1:8080:ok\n",
    );
    const output = await createGrepTool(files()).call({
      pattern: "needle here",
      path: "my-log-1.txt",
      context: 1,
    });
    expect(output).toBe(
      [
        "my-log-1.txt:",
        "  Line 1- time 12:30:45",
        "  Line 2: needle here",
        "  Line 3- port 127.0.0.1:8080:ok",
      ].join("\n"),
    );
  });
});

describe("find", () => {
  test("plain text matches anywhere in the name, ignoring case", async () => {
    expect(await createFindTool(files()).call({ name: "APP" })).toBe("src/app.test.ts\nsrc/app.ts");
  });

  test("wildcards match the whole name", async () => {
    expect(await createFindTool(files()).call({ name: "*.md" })).toBe("README.md");
    expect(await createFindTool(files()).call({ name: "app.te*" })).toBe("src/app.test.ts");
  });

  test("a name with a slash is matched against the path", async () => {
    expect(await createFindTool(files()).call({ name: "deep/util" })).toBe("src/deep/util.ts");
  });

  test("finds folders when asked and never lists dependencies or git", async () => {
    expect(await createFindTool(files()).call({ name: "deep", type: "directory" })).toBe(
      "src/deep",
    );
    expect(await createFindTool(files()).call({ name: "index" })).toBe("Nothing found.");
    expect(await createFindTool(files()).call({ name: "config" })).toBe("Nothing found.");
  });

  test("maxDepth keeps the search near the top", async () => {
    expect(await createFindTool(files()).call({ name: "ts", maxDepth: 1 })).toBe("Nothing found.");
    expect(await createFindTool(files()).call({ name: "util", maxDepth: 3 })).toBe(
      "src/deep/util.ts",
    );
  });

  test("a folder whose name starts with a dash is a folder, not an option", async () => {
    mkdirSync(join(dir, "-odd"));
    writeFileSync(join(dir, "-odd/inside.txt"), "x");
    expect(await createFindTool(files()).call({ name: "inside", path: "-odd" })).toBe(
      "-odd/inside.txt",
    );
    expect(await createGrepTool(files()).call({ pattern: "x", path: "-odd" })).toBe(
      "-odd/inside.txt:\n  Line 1: x",
    );
  });

  test("a folder that does not exist is an error", async () => {
    await expect(createFindTool(files()).call({ name: "x", path: "nope" })).rejects.toThrow();
  });

  test("escapes bracket characters in filenames so fnmatch does not treat them as character classes", async () => {
    writeFileSync(join(dir, "src/[id].tsx"), "export default null;");
    expect(await createFindTool(files()).call({ name: "[id].tsx" })).toBe("src/[id].tsx");
  });
});

describe("glob", () => {
  test("matches a path pattern", async () => {
    expect(await createGlobTool(files()).call({ pattern: "src/**/*.ts" })).toBe(
      "src/app.test.ts\nsrc/app.ts\nsrc/deep/util.ts",
    );
    expect(await createGlobTool(files()).call({ pattern: "**/*.test.ts" })).toBe("src/app.test.ts");
  });

  test("matches relative to the folder searched and returns workspace-relative paths", async () => {
    expect(await createGlobTool(files()).call({ pattern: "*.ts", path: "src" })).toBe(
      "src/app.test.ts\nsrc/app.ts",
    );
  });

  test("never matches inside node_modules", async () => {
    expect(await createGlobTool(files()).call({ pattern: "**/index.ts" })).toBe("No files match.");
  });

  test("limits and says how many were left out", async () => {
    const output = await createGlobTool(files()).call({ pattern: "**/*.ts", maxResults: 1 });
    expect(output.split("\n")).toEqual([
      "src/app.test.ts",
      "[2 more not shown; narrow the search]",
    ]);
  });

  test("rejects search paths that escape the workspace", async () => {
    for (const outside of ["..", "../other", "src/../../outside", "/etc"]) {
      await expect(
        createGrepTool(files()).call({ pattern: "Alpha", path: outside }),
      ).rejects.toThrow("outside the workspace");
      await expect(createFindTool(files()).call({ name: "app", path: outside })).rejects.toThrow(
        "outside the workspace",
      );
      await expect(
        createGlobTool(files()).call({ pattern: "*.ts", path: outside }),
      ).rejects.toThrow("outside the workspace");
    }
  });
});
