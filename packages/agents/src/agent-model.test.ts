import { describe, expect, test } from "bun:test";
import { createTool, type Message } from "@anvia/core";
import { isStreamingCompletionModel } from "@anvia/core/completion";
import { z } from "zod";

import { CODING_SUMMARY_INSTRUCTIONS } from "./compaction-instructions";
import {
  compactionFor,
  contextTokenCounter,
  outputLimitFor,
  resolveAgentModel,
} from "./agent-model";
import { createCodingAgent } from "./coding-agent";
import { scriptedModel } from "./testing/scripted-model";

const model = scriptedModel([]);

describe("resolveAgentModel", () => {
  test("a ready model comes as it is, with no reasoning control", () => {
    const resolved = resolveAgentModel({ model });
    expect(resolved.model).toBe(model);
    expect(resolved.controls).toBeUndefined();
    expect(resolved.retries).toEqual({ maxAttempts: 5 });
  });

  test("a provider's config brings the reasoning effort chosen", () => {
    const anthropic = resolveAgentModel({ provider: "anthropic", apiKey: "k" });
    expect(anthropic.controls).toBeUndefined();

    const openai = resolveAgentModel({ provider: "openai", apiKey: "k", reasoningEffort: "high" });
    expect(openai.controls).toEqual({ reasoningEffort: "high" });
  });
});

describe("the output limit", () => {
  async function sentTo(
    modelId: string,
    call: (model: ReturnType<typeof resolveAgentModel>["model"]) => Promise<unknown>,
  ) {
    const bodies: Record<string, unknown>[] = [];
    const server = Bun.serve({
      port: 0,
      async fetch(request) {
        bodies.push((await request.json()) as Record<string, unknown>);
        return Response.json({ error: { type: "error", message: "stop here" } }, { status: 400 });
      },
    });
    try {
      const { model } = resolveAgentModel({
        provider: "anthropic",
        apiKey: "k",
        modelId,
        baseUrl: `http://localhost:${server.port}/v1`,
      });
      await call(model).catch(() => undefined);
    } finally {
      await server.stop(true);
    }
    return bodies[0];
  }

  test("a streamed reply from an Anthropic model uses the model's output limit", async () => {
    const { maxTokens } = resolveAgentModel({
      provider: "anthropic",
      apiKey: "k",
      modelId: "claude-sonnet-5-5",
    });
    expect(maxTokens).toBe(128_000);
    const body = await sentTo("claude-sonnet-5-5", async (model) => {
      if (!isStreamingCompletionModel(model)) throw new Error("Anthropic models stream");

      for await (const _ of model.streamCompletion({
        chatHistory: [{ role: "user", content: "hello" }],
        documents: [],
        tools: [],
        maxTokens,
      })) {
      }
    });
    expect(body?.max_tokens).toBe(128_000);
    expect(body?.stream).toBe(true);
  });

  test("a non-streamed Anthropic call uses the same limit and streams when above the SDK cap", async () => {
    const maxTokens = outputLimitFor({
      provider: "anthropic",
      apiKey: "k",
      modelId: "claude-haiku-5-5",
    });
    expect(maxTokens).toBe(128_000);
    const body = await sentTo("claude-haiku-5-5", (model) =>
      model.completion({
        chatHistory: [{ role: "user", content: "hello" }],
        documents: [],
        tools: [],
        maxTokens,
      }),
    );
    expect(body?.max_tokens).toBe(128_000);
    expect(body?.stream).toBe(true);
  });

  test("Anthropic output limits respect smaller windows, older models, custom overrides, and Anthropic-wire proxies", () => {
    expect(
      outputLimitFor({ provider: "anthropic", apiKey: "k", modelId: "claude-sonnet-4-6" }),
    ).toBe(64_000);
    expect(
      outputLimitFor({ provider: "anthropic", apiKey: "k", modelId: "claude-sonnet-4-5" }),
    ).toBe(32_000);
    expect(
      outputLimitFor({
        provider: "anthropic",
        apiKey: "k",
        modelId: "claude-3-5-sonnet-20241022",
      }),
    ).toBe(8_192);
    expect(
      outputLimitFor({ provider: "anthropic", apiKey: "k", modelId: "unknown-claude-model" }),
    ).toBe(16_000);
    expect(
      outputLimitFor({
        provider: "openai-compatible",
        wireProtocol: "anthropic",
        baseUrl: "https://gw.test",
        modelId: "claude-sonnet-5-5",
      }),
    ).toBe(128_000);
    expect(
      outputLimitFor({
        provider: "openai-compatible",
        wireProtocol: "anthropic",
        baseUrl: "https://gw.test",
        modelId: "custom-model",
        contextWindow: 1_000_000,
        maxOutputTokens: 64_000,
      }),
    ).toBe(64_000);
  });

  test("passing a context window to an Anthropic model preserves its catalog output limit", () => {
    const { model: sonnet } = resolveAgentModel({
      provider: "anthropic",
      apiKey: "k",
      modelId: "claude-sonnet-5-5",
      contextWindow: 1_000_000,
    });
    expect(sonnet.contextLimits).toEqual({
      contextWindow: 1_000_000,
      maxOutputTokens: 128_000,
    });
  });

  test("other providers keep their own default", () => {
    expect(resolveAgentModel({ provider: "openai", apiKey: "k" }).maxTokens).toBeUndefined();
    expect(resolveAgentModel({ model }).maxTokens).toBeUndefined();
    expect(outputLimitFor({ provider: "openai", apiKey: "k" })).toBeUndefined();
  });
});

describe("the summary's output limit", () => {
  async function summaryRequestFor(provider: "openai" | "anthropic") {
    const bodies: Record<string, unknown>[] = [];
    const server = Bun.serve({
      port: 0,
      async fetch(request) {
        bodies.push((await request.json()) as Record<string, unknown>);
        return Response.json({ error: { message: "stop here" } }, { status: 400 });
      },
    });
    try {
      const source = {
        provider,
        apiKey: "k",
        modelId: "some-model",
        baseUrl: `http://localhost:${server.port}/v1`,
        contextWindow: 100_000,
      } as const;
      const compaction = compactionFor(source, resolveAgentModel(source).model);
      await compaction
        ?.compactor({ messages: [{ role: "user", content: "hello" }] } as Parameters<
          NonNullable<typeof compaction>["compactor"]
        >[0])
        .catch(() => undefined);
    } finally {
      await server.stop(true);
    }
    return bodies[0] ?? {};
  }

  test("a provider with no required limit is asked for a summary with none", async () => {
    const body = await summaryRequestFor("openai");
    expect(body).not.toHaveProperty("max_tokens");
    expect(body).not.toHaveProperty("max_completion_tokens");
    expect(body).not.toHaveProperty("max_output_tokens");
  });

  test("Anthropic still gets the limit it requires", async () => {
    expect((await summaryRequestFor("anthropic")).max_tokens).toBe(16_000);
  });
});

describe("history from another provider, sent to the Responses API", () => {
  test("a tool call another provider issued is sent without an item id, matched to its result", async () => {
    const bodies: { input: Record<string, unknown>[] }[] = [];
    const server = Bun.serve({
      port: 0,
      async fetch(request) {
        bodies.push((await request.json()) as { input: Record<string, unknown>[] });
        return Response.json({ error: { message: "stop here" } }, { status: 400 });
      },
    });
    try {
      const { model } = resolveAgentModel({
        provider: "openai",
        apiKey: "k",
        modelId: "gpt-5",
        baseUrl: `http://localhost:${server.port}/v1`,
      });
      await model
        .completion({
          chatHistory: [
            { role: "user", content: "hello" },
            {
              role: "assistant",
              content: [
                {
                  type: "tool-call",
                  toolCallId: "toolu_014fPacb",
                  toolName: "send_message",
                  input: { text: "hi" },
                },
              ],
              metadata: {
                anvia: {
                  generation: {
                    provider: "anthropic",
                    modelId: "claude",
                    usage: {
                      inputTokens: 1,
                      outputTokens: 1,
                      totalTokens: 2,
                      cachedInputTokens: 0,
                      cacheCreationInputTokens: 0,
                    },
                  },
                },
              },
            },
            {
              role: "tool",
              content: [
                {
                  type: "tool-result",
                  toolCallId: "toolu_014fPacb",
                  toolName: "send_message",
                  output: { type: "json", value: { sent: true } },
                },
              ],
            },
            { role: "user", content: "what tools do you have?" },
          ],
          documents: [],
          tools: [],
        })
        .catch(() => undefined);
    } finally {
      await server.stop(true);
    }

    const items = bodies[0]!.input;
    const sentCall = items.find((item) => item.type === "function_call")!;
    const sentResult = items.find((item) => item.type === "function_call_output")!;
    expect(sentCall.id).toBeUndefined();
    expect(sentCall.call_id).toBe("toolu_014fPacb");
    expect(sentResult.call_id).toBe(sentCall.call_id);
  });
});

describe("compactionFor", () => {
  test("summarizes at 70% of the model's context window", () => {
    const source = { provider: "openai", apiKey: "k", contextWindow: 100_000 } as const;
    expect(compactionFor(source, model)?.trigger).toEqual({ afterTokens: 70_000 });
  });

  test("a size the host gave wins over the window, and works without one", () => {
    const windowed = { provider: "openai", apiKey: "k", contextWindow: 100_000 } as const;
    expect(compactionFor(windowed, model, 5_000)?.trigger).toEqual({ afterTokens: 5_000 });
    expect(compactionFor({ model }, model, 5_000)?.trigger).toEqual({ afterTokens: 5_000 });
  });

  test("null disables automatic compaction even when a context window is known", () => {
    const windowed = { provider: "openai", apiKey: "k", contextWindow: 100_000 } as const;
    expect(compactionFor(windowed, model, null)).toBeUndefined();
  });

  test("the summary request carries no temperature, which reasoning models refuse", async () => {
    const bodies: Record<string, unknown>[] = [];
    const server = Bun.serve({
      port: 0,
      async fetch(request) {
        bodies.push((await request.json()) as Record<string, unknown>);
        return Response.json({ error: { message: "stop here" } }, { status: 400 });
      },
    });
    try {
      const source = {
        provider: "openai",
        apiKey: "k",
        modelId: "gpt-5",
        baseUrl: `http://localhost:${server.port}/v1`,
        contextWindow: 100_000,
      } as const;
      const { model: provider } = resolveAgentModel(source);
      const messages = [{ role: "user", content: "hello" }] as never;
      await compactionFor(source, provider)!
        .compactor({ messages, abortSignal: undefined } as never)
        .catch(() => undefined);
    } finally {
      await server.stop(true);
    }

    expect(bodies[0]).toBeDefined();
    expect(bodies[0]).not.toHaveProperty("temperature");
  });

  test("the summary request carries the instructions it is given, else Anvia's own", async () => {
    const bodies: string[] = [];
    const server = Bun.serve({
      port: 0,
      async fetch(request) {
        bodies.push(JSON.stringify(await request.json()));
        return Response.json({ error: { message: "stop here" } }, { status: 400 });
      },
    });
    try {
      const source = {
        provider: "openai",
        apiKey: "k",
        modelId: "gpt-5",
        baseUrl: `http://localhost:${server.port}/v1`,
        contextWindow: 100_000,
      } as const;
      const { model: provider } = resolveAgentModel(source);
      const messages = [{ role: "user", content: "hello" }] as never;
      for (const instructions of [CODING_SUMMARY_INSTRUCTIONS, undefined]) {
        await compactionFor(source, provider, undefined, instructions)!
          .compactor({ messages, abortSignal: undefined } as never)
          .catch(() => undefined);
      }
    } finally {
      await server.stop(true);
    }

    expect(bodies[0]).toContain("Files and commands");
    expect(bodies[1]).not.toContain("Files and commands");
    expect(bodies[1]).toContain("future agent memory");
  });

  test("with neither there is nothing to measure against, so history is left whole", () => {
    expect(compactionFor({ provider: "openai", apiKey: "k" }, model)).toBeUndefined();
    expect(compactionFor({ model }, model)).toBeUndefined();
  });

  test("counts system instructions and tool definitions alongside messages at 3 chars per token", async () => {
    const tool = createTool({
      name: "inspect_workspace",
      description: "Inspects files in the workspace. ".repeat(60),
      inputSchema: z.object({
        path: z.string().describe("Relative file path inside the repository."),
      }),
      handler: async () => "ok",
    });
    const instructions = "System rules. ".repeat(300);
    const messages: Message[] = [{ role: "user", content: "x".repeat(3_000) }];

    const bare = contextTokenCounter();
    const withContext = contextTokenCounter({ instructions, tools: [tool] });

    expect(await withContext([])).toBe(0);
    const bareTokens = await bare(messages);
    const fullTokens = await withContext(messages);

    expect(bareTokens).toBeGreaterThan(1_000);
    expect(fullTokens).toBeGreaterThan(bareTokens + Math.floor(instructions.length / 3));
  });

  test("bounds inline base64 media payloads instead of counting raw base64 bytes as text", async () => {
    const counter = contextTokenCounter();
    const hugeImage: Message[] = [
      {
        role: "user",
        content: [
          { type: "text", text: "look at this" },
          {
            type: "image",
            image: { type: "data", data: "A".repeat(200_000) },
            mediaType: "image/png",
          },
        ],
      },
    ];

    const tokens = await counter(hugeImage);
    expect(tokens).toBeLessThan(3_000);
  });

  test("coding agent compaction counts its own instructions and tools toward the 70% trigger", async () => {
    const bigTool = createTool({
      name: "huge_mcp_tool",
      description: "D".repeat(9_000),
      inputSchema: z.object({ query: z.string() }),
      handler: async () => "ok",
    });
    const baseOptions = {
      provider: "openai" as const,
      apiKey: "k",
      modelId: "gpt-5",
      contextWindow: 100_000,
    };
    const small = createCodingAgent({ ...baseOptions, tools: [], questions: false });
    const large = createCodingAgent({
      ...baseOptions,
      tools: [bigTool],
      questions: false,
      project: "P".repeat(9_000),
    });
    const messages: Message[] = [{ role: "user", content: "hello" }];

    const smallTokens = await small.compaction!.tokenCounter!(messages);
    const largeTokens = await large.compaction!.tokenCounter!(messages);

    expect(largeTokens - smallTokens).toBeGreaterThanOrEqual(6_000);
  });

  test("caps fixed overhead below a tight custom afterTokens trigger so compaction cannot loop on turn 1", async () => {
    const hugeTool = createTool({
      name: "huge_schema_tool",
      description: "D".repeat(150_000),
      inputSchema: z.object({ query: z.string() }),
      handler: async () => "ok",
    });
    const { compaction } = createCodingAgent({
      provider: "openai",
      apiKey: "k",
      modelId: "gpt-5",
      contextWindow: 1_000_000,
      compactAfterTokens: 40_000,
      tools: [hugeTool],
      questions: false,
    });

    const shortTurnTokens = await compaction!.tokenCounter!([{ role: "user", content: "hello" }]);
    expect(shortTurnTokens).toBeLessThan(40_000 - 15_000);

    const longConversationTokens = await compaction!.tokenCounter!([
      { role: "user", content: "x".repeat(54_000) },
    ]);
    expect(longConversationTokens).toBeGreaterThanOrEqual(40_000);
  });
});
