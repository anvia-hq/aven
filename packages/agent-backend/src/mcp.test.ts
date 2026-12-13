import { createTool } from "@anvia/core";
import { ToolOutput } from "@anvia/core/tool";
import { createForkTools } from "@aven/agents/tools/forks";
import { describe, expect, test } from "bun:test";
import { z } from "zod";

import { backendMcpTools, callAvenTool, callAvenToolResult, mcpInputSchema } from "./mcp";
import type { BackendToolHost } from "./types";

const command = createTool({
  name: "exec_command",
  description: "Run a command",
  inputSchema: z.object({ command: z.string() }),
  async handler({ command: line }, context) {
    context?.abortSignal?.throwIfAborted();
    return { status: "exited", exitCode: 0, stdout: line, stderr: "" };
  },
});

const question = {
  questions: [
    {
      id: "color",
      text: "Which color?",
      choices: [
        { label: "Red", value: "red" },
        { label: "Blue", value: "blue" },
      ],
    },
  ],
};

describe("Aven tools on the hosted backend MCP server", () => {
  test("parks on a question and on a secret until the person answers", async () => {
    const parked: string[] = [];
    const host: BackendToolHost = {
      onPark: async (asked) => {
        parked.push(asked.name);

        if (asked.name !== "prompt_form") expect(asked.questions[0]?.id).toBe("color");

        return "The person answered:\ncolor: red";
      },
    };
    expect(await callAvenTool("ask_user", question, host)).toContain("color: red");
    expect(await callAvenTool("request_secret", question, host)).toContain("color: red");
    expect(parked).toEqual(["ask_user", "request_secret"]);
  });

  test("exposes generative UI tools on attended hosted runs and parks on prompt_form", async () => {
    const attended = (await backendMcpTools({})).map((tool) => tool.name);
    expect(attended).toContain("compose_ui");
    expect(attended).toContain("show_chart");
    expect(attended).toContain("prompt_form");

    const unattended = (await backendMcpTools({ questions: false })).map((tool) => tool.name);
    expect(unattended).not.toContain("compose_ui");
    expect(unattended).not.toContain("prompt_form");

    const parked: string[] = [];
    const result = await callAvenTool(
      "prompt_form",
      {
        rootId: "root",
        nodes: [
          { id: "root", kind: "card", title: "Config", childIds: ["go"] },
          { id: "go", kind: "button", label: "Apply", action: { type: "submit_form" } },
        ],
      },
      {
        onPark: async (asked) => {
          parked.push(asked.name);
          return '{"ok":true}';
        },
      },
    );
    expect(parked).toEqual(["prompt_form"]);
    expect(result).toBe('{"ok":true}');
  });

  test("offers open_browser on attended hosted runs and omits it when questions are off", async () => {
    const attended = (await backendMcpTools({})).map((tool) => tool.name);
    expect(attended).toContain("open_browser");

    const unattended = (await backendMcpTools({ questions: false })).map((tool) => tool.name);
    expect(unattended).not.toContain("open_browser");

    expect(await callAvenTool("open_browser", { port: 5173 }, {})).toContain(
      "http://localhost:5173",
    );
    expect(await callAvenTool("open_browser", { port: 5173, path: "/dashboard" }, {})).toContain(
      "http://localhost:5173/dashboard",
    );
  });

  test("offers the fork tools, stop_fork among them, and runs it against the fork host", async () => {
    const stopped: string[] = [];
    const id = crypto.randomUUID();
    const catalog = createForkTools({
      start: async () => ({ id, title: "x" }),
      status: async () => {
        throw new Error("unused");
      },
      stop: async (forkId) => {
        stopped.push(forkId);
        return {
          id: forkId,
          title: "x",
          running: false,
          archived: false,
          error: null,
          lastMessage: "",
          stopped: true,
        };
      },
      take: async () => ({ empty: true }),
    });
    const host = { catalog } as BackendToolHost;

    const names = (await backendMcpTools(host)).map((tool) => tool.name);
    expect(names).toContain("stop_fork");

    const text = await callAvenTool("stop_fork", { id }, host);
    expect(stopped).toEqual([id]);
    expect(text).toContain("cancelled");
  });

  test("runs a sandbox tool and stops it when the run is cancelled", async () => {
    const signal = AbortSignal.abort();
    const text = await callAvenTool(
      "exec_command",
      { command: "ls" },
      { catalog: [command], signal },
    );
    expect(text.toLowerCase()).toContain("abort");
    expect(
      await callAvenTool("exec_command", { command: "pwd" }, { catalog: [command] }),
    ).toContain("pwd");
  });

  test("adds a message the person sent while the agent works to the next tool result", async () => {
    const pending = [
      {
        text: "Check out the branch first.",
        images: [{ mediaType: "image/png", data: "QUJDRA==" }],
      },
    ];
    const host: BackendToolHost = {
      catalog: [command],
      steered: () => pending.shift(),
    };
    const tool = (await backendMcpTools(host)).find((item) => item.name === "exec_command");
    const first = JSON.stringify(await tool?.handler({ command: "pwd" }));
    expect(first).toContain("Check out the branch first.");
    expect(first).toContain('"type":"image"');
    expect(first).toContain("QUJDRA==");
    const second = JSON.stringify(await tool?.handler({ command: "pwd" }));
    expect(second).not.toContain("Check out");
  });

  test("shows an artifact the tool saved", async () => {
    const shown: unknown[] = [];
    const artifact = createTool({
      name: "show_artifact",
      description: "Show a file",
      inputSchema: z.object({ path: z.string() }),
      async handler() {
        return { artifacts: [{ name: "chart.png", mediaType: "image/png" }], paths: ["chart.png"] };
      },
    });
    const text = await callAvenTool(
      "show_artifact",
      { path: "chart.png" },
      { catalog: [artifact], shown: (artifacts) => shown.push(artifacts) },
    );
    expect(text).toContain("chart.png");
    expect(shown).toEqual([[{ name: "chart.png", mediaType: "image/png" }]]);
  });

  test("calls the host it was given, not another person's", async () => {
    const seen: unknown[] = [];
    const alice: BackendToolHost = {
      memory: async (input) => {
        seen.push(input);
        return "alice-note";
      },
    };
    const bob: BackendToolHost = { memory: async () => "bob-note" };
    expect(await callAvenTool("memory", { command: "view", path: "a.md" }, alice)).toBe(
      "alice-note",
    );
    expect(seen).toEqual([{ command: "view", path: "a.md" }]);
    expect(await callAvenTool("memory", { command: "view", path: "b.md" }, bob)).toBe("bob-note");
    expect(seen).toEqual([{ command: "view", path: "a.md" }]);
  });

  test("says when the run has no such tool host and marks structured errors", async () => {
    expect(await callAvenToolResult("memory", { command: "view" }, {})).toEqual({
      text: "This run has no memory.",
      isError: true,
    });
    expect(await callAvenToolResult("unknown", {}, {})).toEqual({
      text: "This agent has no tool named unknown",
      isError: true,
    });

    const failing = createTool({
      name: "boom",
      description: "Fails",
      inputSchema: z.object({}),
      async handler() {
        throw new Error("disk full");
      },
    });
    const tools = await backendMcpTools({ catalog: [failing] });
    const tool = tools.find((item) => item.name === "boom");
    const result = await tool?.handler({});
    expect(result).toEqual({
      content: [{ type: "text", text: "disk full" }],
      isError: true,
    });
  });

  test("dispatches spawn_agent through host.runSubagent even when catalog has a stub", async () => {
    const catalogCalls: string[] = [];
    const subagentCalls: string[] = [];
    const catalogStub = createTool({
      name: "spawn_agent",
      description: "stub",
      inputSchema: z.object({}),
      async handler() {
        catalogCalls.push("wrong");
        return "wrong";
      },
    });
    const host: BackendToolHost = {
      catalog: [catalogStub],
      runSubagent: async (task) => {
        subagentCalls.push(task.prompt);
        return `found ${task.description}`;
      },
    };
    const tools = await backendMcpTools(host);
    const spawn = tools.find((item) => item.name === "spawn_agent");
    expect(spawn).toBeDefined();
    const mcpResult = await spawn!.handler({
      tasks: [{ description: "auth", prompt: "where is login?", type: "explore" }],
    });
    expect(mcpResult.isError).toBeUndefined();
    expect(JSON.stringify(mcpResult.content)).toContain("found auth");

    const direct = await callAvenToolResult(
      "spawn_agent",
      { tasks: [{ description: "db", prompt: "where is schema?", type: "explore" }] },
      host,
    );
    expect(direct.isError).toBe(false);
    expect(direct.text).toContain("found db");
    expect(subagentCalls).toEqual(["where is login?", "where is schema?"]);
    expect(catalogCalls).toEqual([]);
  });

  test("dispatches web_search through host.webSearch via backendMcpTools and callAvenTool", async () => {
    const requests: { url: string; auth: string | null; body: string }[] = [];
    const fakeFetch = (async (url: string | URL | Request, init?: RequestInit) => {
      const headers = new Headers(init?.headers);
      requests.push({
        url: String(url),
        auth: headers.get("authorization"),
        body: String(init?.body ?? ""),
      });
      return Response.json({
        answer: "Bun is fast",
        results: [{ title: "Bun", url: "https://bun.sh", content: "runtime" }],
      });
    }) as typeof fetch;

    const host: BackendToolHost = { webSearch: { apiKey: "tvly-secret-key" } };
    const tools = await backendMcpTools(host, { fetch: fakeFetch });
    const search = tools.find((item) => item.name === "web_search");
    expect(search).toBeDefined();
    const mcpResult = await search!.handler({ query: "bun runtime" });
    expect(mcpResult.isError).toBeUndefined();
    expect(JSON.stringify(mcpResult.content)).toContain("Bun is fast");

    const direct = await callAvenToolResult("web_search", { query: "aven" }, host, {
      fetch: fakeFetch,
    });
    expect(direct.isError).toBe(false);
    expect(direct.text).toContain("https://bun.sh");
    expect(requests).toHaveLength(2);
    expect(requests[0]?.auth).toBe("Bearer tvly-secret-key");
    expect(requests[0]?.body).toContain("bun runtime");
  });

  test("calls tool.definition once per catalog tool and preserves JSON schema", async () => {
    let definitions = 0;
    const base = createTool({
      name: "read_note",
      description: "Read a note",
      inputSchema: z.object({
        path: z.string().describe("File path"),
        lines: z.number().optional(),
      }),
      async handler() {
        return "ok";
      },
    });
    const counted = {
      ...base,
      definition: async (model: string) => {
        definitions += 1;
        return base.definition(model);
      },
    };
    const tools = await backendMcpTools({ catalog: [counted], questions: false });
    expect(definitions).toBe(1);
    expect(tools[0]?.inputSchema).toMatchObject({
      type: "object",
      properties: {
        path: { type: "string", description: "File path" },
        lines: { type: "number" },
      },
      required: ["path"],
    });
  });

  test("preserves primitive, enum, array, object and required types in MCP Zod shapes for Claude", async () => {
    const runCommand = createTool({
      name: "exec_command",
      description: "Run a command",
      inputSchema: z.object({
        command: z.string().describe("Shell command"),
        background: z.boolean().optional().describe("Run in background"),
        timeoutMs: z.number().int().min(1000).max(600000).optional(),
        mode: z.enum(["fast", "full"]).default("fast"),
        items: z
          .array(
            z.object({
              port: z.number().int().min(1).max(65535),
              label: z.string().optional(),
            }),
          )
          .optional(),
      }),
      async handler() {
        return "ok";
      },
    });
    const tools = await backendMcpTools({
      catalog: [runCommand],
      runSubagent: async () => "done",
    });

    const openBrowser = tools.find((item) => item.name === "open_browser");
    expect(openBrowser).toBeDefined();
    expect(mcpInputSchema(openBrowser!.shape)).toMatchObject({
      type: "object",
      properties: {
        port: { type: "integer", minimum: 1, maximum: 65535 },
      },
      required: ["port"],
    });

    const exec = tools.find((item) => item.name === "exec_command");
    expect(exec).toBeDefined();
    expect(mcpInputSchema(exec!.shape)).toMatchObject({
      type: "object",
      properties: {
        command: { type: "string", description: "Shell command" },
        background: { type: "boolean", description: "Run in background" },
        timeoutMs: { type: "integer", minimum: 1000, maximum: 600000 },
        mode: { type: "string", enum: ["fast", "full"] },
        items: {
          type: "array",
          items: {
            type: "object",
            properties: {
              port: { type: "integer", minimum: 1, maximum: 65535 },
              label: { type: "string" },
            },
            required: ["port"],
          },
        },
      },
      required: ["command"],
    });

    const execValidator = z.object(exec!.shape);
    expect(execValidator.safeParse({ command: "ls" }).success).toBe(true);
    expect(
      execValidator.safeParse({ command: "ls", background: true, timeoutMs: 5000 }).success,
    ).toBe(true);
    expect(execValidator.safeParse({ command: "ls", background: "true" }).success).toBe(false);
    expect(z.object(openBrowser!.shape).safeParse({ port: "5173" }).success).toBe(false);
    expect(z.object(openBrowser!.shape).safeParse({ port: 5173 }).success).toBe(true);

    const spawn = tools.find((item) => item.name === "spawn_agent");
    expect(spawn).toBeDefined();
    expect(
      z.object(spawn!.shape).safeParse({ tasks: [{ description: "check", prompt: "inspect" }] })
        .success,
    ).toBe(true);
  });

  test("converts Zod shapes to JSON schema with primitive, array and object types", () => {
    const schema = mcpInputSchema({
      query: z.string().describe("Search query"),
      tags: z.array(z.string()).optional(),
      options: z.object({ exact: z.boolean() }).optional(),
    });
    expect(schema).toMatchObject({
      type: "object",
      properties: {
        query: { type: "string", description: "Search query" },
        tags: { type: "array", items: { type: "string" } },
        options: {
          type: "object",
          properties: { exact: { type: "boolean" } },
          required: ["exact"],
        },
      },
      required: ["query"],
      additionalProperties: true,
    });
  });

  test("turns rich ToolOutput.content image files into MCP image content blocks", async () => {
    const viewImage = createTool({
      name: "view_image",
      description: "View an image",
      inputSchema: z.object({ path: z.string() }),
      async handler({ path }) {
        return ToolOutput.content([
          { type: "text", text: `${path} (image/png, 4 bytes)` },
          {
            type: "file",
            data: { type: "data", data: "QUJDRA==" },
            mediaType: "image/png",
            filename: "shot.png",
          },
        ]);
      },
    });
    const tools = await backendMcpTools({ catalog: [viewImage], questions: false });
    const result = await tools[0]!.handler({ path: "shot.png" });
    expect(result).toEqual({
      content: [
        { type: "text", text: "shot.png (image/png, 4 bytes)" },
        { type: "image", data: "QUJDRA==", mimeType: "image/png" },
      ],
    });
  });
});
