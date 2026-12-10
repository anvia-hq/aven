import { COCKPIT_IMAGE_MAX_BYTES } from "@aven/protocol/cockpit";
import { describe, expect, test } from "bun:test";

import { createCockpitTool } from "./cockpit";
import type { CockpitCommand } from "@aven/protocol/types";

const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]);

type Input = Record<string, unknown>;
const call = (tool: ReturnType<typeof createCockpitTool>, input: Input) =>
  tool.call(input as Parameters<typeof tool.call>[0]);

describe("cockpit", () => {
  test("a bot's tool names the command and only the fields given", async () => {
    const asked: CockpitCommand[] = [];
    const tool = createCockpitTool(async (command) => (asked.push(command), "ok"), "write");
    await call(tool, {
      command: "create",
      kind: "tasks",
      title: "Ship",
      body: "- [ ] CI",
      due_date: "2026-12-01",
    });
    await call(tool, { command: "update", kind: "notes", id: "n1", pinned: true });
    expect(asked).toEqual([
      {
        command: "create",
        kind: "tasks",
        fields: { title: "Ship", body: "- [ ] CI", dueDate: "2026-12-01" },
      },
      { command: "update", kind: "notes", id: "n1", fields: { pinned: true } },
    ]);
  });

  test("converting an inbox item names its id and only the overrides given, and a thread cannot", async () => {
    const asked: CockpitCommand[] = [];
    const tool = createCockpitTool(async (command) => (asked.push(command), "ok"), "write");
    await call(tool, { command: "convert", id: "i1", priority: "high", status: "todo" });
    await call(tool, { command: "convert", id: "i2" });
    await expect(call(tool, { command: "convert" })).rejects.toThrow("convert needs id");
    expect(asked).toEqual([
      { command: "convert", id: "i1", fields: { priority: "high", status: "todo" } },
      { command: "convert", id: "i2", fields: {} },
    ]);

    const reader = createCockpitTool(async () => "ok", "read");
    await expect(call(reader, { command: "convert", id: "i1" })).rejects.toThrow();
  });

  test("a thread's tool only reads: a write is refused before the host is asked", async () => {
    const asked: CockpitCommand[] = [];
    const tool = createCockpitTool(async (command) => (asked.push(command), "ok"), "read");
    expect(await call(tool, { command: "list", kind: "inbox", tag: "work" })).toBe("ok");
    await expect(call(tool, { command: "create", kind: "inbox", title: "x" })).rejects.toThrow();
    await expect(call(tool, { command: "delete", kind: "inbox", id: "i1" })).rejects.toThrow();
    expect(asked).toEqual([{ command: "list", kind: "inbox", tag: "work" }]);
    const definition = JSON.stringify(await tool.definition(""));
    expect(definition).toContain("only read");
    expect(definition).not.toContain('"body"');
  });

  test("a command without what it needs is refused before the host is asked", async () => {
    const tool = createCockpitTool(async () => "ok", "write");
    await expect(call(tool, { command: "get", kind: "notes" })).rejects.toThrow("get needs id");
  });

  test("attaches local image files as base64 and rejects non-images, oversized files, or missing workspace", async () => {
    const asked: CockpitCommand[] = [];
    const files = {
      async readFile({ path }: { path: string }) {
        if (path === "chart.png") return PNG;

        if (path === "huge.png") {
          const big = new Uint8Array(COCKPIT_IMAGE_MAX_BYTES + 1);
          big.set(PNG);
          return big;
        }

        return new TextEncoder().encode("not an image");
      },
    };
    const tool = createCockpitTool(async (command) => (asked.push(command), "ok"), "write", files);
    await call(tool, {
      command: "create",
      kind: "inbox",
      title: "Report",
      body: "See chart",
      images: [{ path: "chart.png", caption: "Weekly" }],
    });
    expect(asked).toEqual([
      {
        command: "create",
        kind: "inbox",
        fields: {
          title: "Report",
          body: "See chart",
          images: [
            {
              data: Buffer.from(PNG).toString("base64"),
              mediaType: "image/png",
              caption: "Weekly",
            },
          ],
        },
      },
    ]);

    await expect(
      call(tool, {
        command: "create",
        kind: "inbox",
        title: "Bad",
        images: [{ path: "notes.txt" }],
      }),
    ).rejects.toThrow("not a PNG, JPEG, GIF or WebP");
    await expect(
      call(tool, {
        command: "create",
        kind: "inbox",
        title: "Huge",
        images: [{ path: "huge.png" }],
      }),
    ).rejects.toThrow("up to 5 MiB");

    const noWorkspace = createCockpitTool(async () => "ok", "write");
    await expect(
      call(noWorkspace, {
        command: "create",
        kind: "inbox",
        title: "No box",
        images: [{ path: "chart.png" }],
      }),
    ).rejects.toThrow("No workspace");
  });

  test("attaches inline base64 or data-URL images without a workspace, including on convert", async () => {
    const asked: CockpitCommand[] = [];
    const tool = createCockpitTool(async (command) => (asked.push(command), "ok"), "write");
    const base64 = Buffer.from(PNG).toString("base64");

    await call(tool, {
      command: "create",
      kind: "notes",
      title: "Diagram",
      images: [{ data: `data:image/png;base64,${base64}`, caption: "Flow" }],
    });
    await call(tool, {
      command: "convert",
      id: "i1",
      images: [{ data: base64, caption: "Spec" }],
    });

    expect(asked).toEqual([
      {
        command: "create",
        kind: "notes",
        fields: {
          title: "Diagram",
          images: [{ data: base64, mediaType: "image/png", caption: "Flow" }],
        },
      },
      {
        command: "convert",
        id: "i1",
        fields: {
          images: [{ data: base64, mediaType: "image/png", caption: "Spec" }],
        },
      },
    ]);

    await expect(
      call(tool, {
        command: "create",
        kind: "tasks",
        title: "Empty",
        images: [{ caption: "Missing source" }],
      }),
    ).rejects.toThrow("either path or data");

    await expect(
      call(tool, {
        command: "create",
        kind: "tasks",
        title: "Bad inline",
        images: [{ data: Buffer.from("not an image").toString("base64") }],
      }),
    ).rejects.toThrow("not a PNG, JPEG, GIF or WebP");

    await expect(
      call(tool, {
        command: "create",
        kind: "tasks",
        title: "Corrupted base64",
        images: [{ data: `${base64}...TRUNCATED!!!` }],
      }),
    ).rejects.toThrow("not valid base64 image data");

    await expect(
      call(tool, {
        command: "create",
        kind: "tasks",
        title: "Both sources",
        images: [{ path: "shot.png", data: base64 }],
      }),
    ).rejects.toThrow("not both");

    await expect(
      call(tool, {
        command: "create",
        kind: "tasks",
        title: "Blank data",
        images: [{ data: "   " }],
      }),
    ).rejects.toThrow();
  });
});
