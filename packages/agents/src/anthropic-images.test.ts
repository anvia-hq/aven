import { describe, expect, test } from "bun:test";
import type { CompletionRequest, Message } from "@anvia/core";

import {
  guardAnthropicChatHistory,
  guardAnthropicMessagesBody,
  withAnthropicImages,
} from "./anthropic-images";
import { scriptedModel } from "./testing/scripted-model";

function pngBase64(width: number, height: number) {
  const bytes = new Uint8Array(24);
  bytes.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a], 0);
  const view = new DataView(bytes.buffer);
  view.setUint32(16, width);
  view.setUint32(20, height);
  return Buffer.from(bytes).toString("base64");
}

function wireImage(width: number, height: number, cacheControl?: Record<string, unknown>) {
  const block: Record<string, unknown> = {
    type: "image",
    source: { type: "base64", media_type: "image/png", data: pngBase64(width, height) },
  };

  if (cacheControl) block.cache_control = cacheControl;

  return block;
}

function countWireImages(body: Record<string, unknown>) {
  let total = 0;
  for (const msg of body.messages as Array<{ content: Array<Record<string, unknown>> }>) {
    for (const block of msg.content) {
      if (block.type === "image") total += 1;

      if (block.type === "tool_result" && Array.isArray(block.content)) {
        for (const inner of block.content as Array<Record<string, unknown>>) {
          if (inner.type === "image") total += 1;
        }
      }
    }
  }
  return total;
}

describe("guardAnthropicMessagesBody", () => {
  test("leaves up to 20 images untouched even when tall screenshots are present", () => {
    const body: Record<string, unknown> = {
      messages: [
        { role: "user", content: [wireImage(1280, 7677)] },
        ...Array.from({ length: 19 }, () => ({
          role: "user",
          content: [wireImage(1280, 900)],
        })),
      ],
    };

    guardAnthropicMessagesBody(body);

    expect(countWireImages(body)).toBe(20);
  });

  test("leaves more than 20 images untouched when all fit within 2000px", () => {
    const body: Record<string, unknown> = {
      messages: Array.from({ length: 25 }, () => ({
        role: "user",
        content: [wireImage(1280, 900)],
      })),
    };

    guardAnthropicMessagesBody(body);

    expect(countWireImages(body)).toBe(25);
  });

  test("omits all older oversized images when crossing 20 images while preserving cache_control", () => {
    const messages = [
      { role: "user", content: [wireImage(1280, 3396, { type: "ephemeral" })] },
      {
        role: "user",
        content: [
          {
            type: "tool_result",
            tool_use_id: "t1",
            content: [{ type: "text", text: "shot" }, wireImage(1280, 3396)],
          },
        ],
      },
      ...Array.from({ length: 17 }, () => ({
        role: "user",
        content: [wireImage(1280, 900)],
      })),
      { role: "user", content: [wireImage(390, 7690)] },
      { role: "user", content: [wireImage(1280, 900)] },
      { role: "user", content: [wireImage(1280, 900)] },
    ];
    const body: Record<string, unknown> = { messages };

    guardAnthropicMessagesBody(body);

    expect(countWireImages(body)).toBe(19);
    expect(messages[0]!.content[0]).toEqual({
      type: "text",
      text: expect.stringContaining("1280x3396"),
      cache_control: { type: "ephemeral" },
    });
    const toolResult = messages[1]!.content[0] as { content: Array<Record<string, unknown>> };
    expect(toolResult.content[1]?.type).toBe("text");
    expect((messages[19]!.content[0] as Record<string, unknown>).type).toBe("text");
    expect((messages[20]!.content[0] as Record<string, unknown>).type).toBe("image");
    expect((messages[21]!.content[0] as Record<string, unknown>).type).toBe("image");
  });

  test("strips thinking blocks in assistant messages after an omitted image while preserving earlier thinking and tool uses", () => {
    const messages: Array<Record<string, unknown>> = [
      {
        role: "assistant",
        content: [
          { type: "thinking", thinking: "before", signature: "sig-before" },
          { type: "text", text: "earliest" },
        ],
      },
      { role: "user", content: [wireImage(1280, 3396)] },
      ...Array.from({ length: 19 }, () => ({
        role: "user",
        content: [wireImage(1280, 900)],
      })),
      {
        role: "assistant",
        content: [
          { type: "thinking", thinking: "plan", signature: "sig-after" },
          { type: "redacted_thinking", data: "opaque" },
          { type: "text", text: "checking" },
          { type: "tool_use", id: "toolu_1", name: "view_image", input: { path: "s0.png" } },
        ],
      },
      {
        role: "assistant",
        content: [{ type: "thinking", thinking: "only thinking", signature: "sig-only" }],
      },
      { role: "user", content: [wireImage(1280, 900)] },
    ];
    const body: Record<string, unknown> = { messages };

    guardAnthropicMessagesBody(body);

    const forwarded = body.messages as Array<{
      role: string;
      content: Array<Record<string, unknown>>;
    }>;
    expect(forwarded[0]!.content.map((block) => block.type)).toEqual(["thinking", "text"]);
    expect(forwarded).toHaveLength(23);
    const afterAssistant = forwarded[21]!;
    expect(afterAssistant.role).toBe("assistant");
    expect(afterAssistant.content.map((block) => block.type)).toEqual(["text", "tool_use"]);
    expect(forwarded[22]!.role).toBe("user");
  });

  test("drops oldest small images instead of the newest tall image when a new tall shot crosses 20", () => {
    const messages = [
      ...Array.from({ length: 22 }, () => ({
        role: "user",
        content: [wireImage(1280, 900)],
      })),
      { role: "user", content: [wireImage(1280, 4500)] },
    ];
    const body: Record<string, unknown> = { messages };

    guardAnthropicMessagesBody(body);

    expect(countWireImages(body)).toBe(20);
    expect((messages[0]!.content[0] as Record<string, unknown>).type).toBe("text");
    expect((messages[2]!.content[0] as Record<string, unknown>).type).toBe("text");
    expect((messages[3]!.content[0] as Record<string, unknown>).type).toBe("image");
    expect((messages[22]!.content[0] as Record<string, unknown>).type).toBe("image");
  });

  test("always omits any single image exceeding 8000px", () => {
    const messages = [{ role: "user", content: [wireImage(1280, 8400)] }];
    const body: Record<string, unknown> = { messages };

    guardAnthropicMessagesBody(body);

    expect(countWireImages(body)).toBe(0);
    expect((messages[0]!.content[0] as { text?: string }).text).toContain("8000px");
  });
});

describe("withAnthropicImages", () => {
  test("replaces oldest oversized tool-result images in chat history without mutating input", async () => {
    const toolImage = (id: string, width: number, height: number): Message => ({
      role: "tool",
      content: [
        {
          type: "tool-result",
          toolCallId: id,
          toolName: "view_image",
          output: {
            type: "content",
            value: [
              { type: "text", text: `${id}.png` },
              {
                type: "file",
                data: { type: "data", data: pngBase64(width, height) },
                mediaType: "image/png",
                filename: `${id}.png`,
              },
            ],
          },
        },
      ],
    });

    const history: Message[] = [
      toolImage("old-tall", 1280, 4000),
      ...Array.from({ length: 20 }, (_, i) => toolImage(`crop-${i}`, 1280, 900)),
    ];

    let seen: Message[] = [];
    const model = withAnthropicImages(
      scriptedModel([
        (request: CompletionRequest) => {
          seen = request.chatHistory;
          return [{ type: "text", text: "ok" }];
        },
      ]),
    );

    await model.completion({ chatHistory: history, documents: [], tools: [] });

    expect(seen).toHaveLength(21);
    const firstResult = seen[0]!.content[0];
    expect(
      firstResult &&
        typeof firstResult === "object" &&
        firstResult.type === "tool-result" &&
        firstResult.output.type === "content" &&
        firstResult.output.value[1]?.type,
    ).toBe("text");
    expect(guardAnthropicChatHistory([toolImage("only", 1280, 4000)])[0]).toBeDefined();
  });

  test("strips reasoning parts after an omitted image in chat history", () => {
    const toolImage = (id: string, width: number, height: number): Message => ({
      role: "tool",
      content: [
        {
          type: "tool-result",
          toolCallId: id,
          toolName: "view_image",
          output: {
            type: "content",
            value: [
              { type: "text", text: `${id}.png` },
              {
                type: "file",
                data: { type: "data", data: pngBase64(width, height) },
                mediaType: "image/png",
                filename: `${id}.png`,
              },
            ],
          },
        },
      ],
    });

    const history: Message[] = [
      {
        role: "assistant",
        content: [
          { type: "reasoning", id: "thinking_0", text: "before", details: [] },
          { type: "text", text: "before" },
        ],
      },
      toolImage("old-tall", 1280, 4000),
      ...Array.from({ length: 19 }, (_, i) => toolImage(`crop-${i}`, 1280, 900)),
      {
        role: "assistant",
        content: [
          { type: "reasoning", id: "thinking_0", text: "after", details: [] },
          { type: "text", text: "keep text" },
        ],
      },
      {
        role: "assistant",
        content: [{ type: "reasoning", id: "thinking_0", text: "drop me", details: [] }],
      },
      toolImage("crop-20", 1280, 900),
    ];

    const guarded = guardAnthropicChatHistory(history);

    expect(guarded).toHaveLength(23);
    expect(Array.isArray(guarded[0]!.content) && guarded[0]!.content.map((p) => p.type)).toEqual([
      "reasoning",
      "text",
    ]);
    expect(Array.isArray(guarded[21]!.content) && guarded[21]!.content.map((p) => p.type)).toEqual([
      "text",
    ]);
    expect(guarded[22]!.role).toBe("tool");
  });
});
