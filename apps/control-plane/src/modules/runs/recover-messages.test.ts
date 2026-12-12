import { describe, expect, test } from "bun:test";
import { messagesToChat } from "@aven/agents/projection";

import { recoverMessages } from "./recover-messages";
import type { ChatMessage } from "@aven/protocol/types";

describe("recoverMessages", () => {
  test("preserves user prompt, attachments, mentions, and streamed assistant text", () => {
    const unsaved: ChatMessage[] = [
      {
        id: "m0",
        role: "user",
        parts: [{ type: "text", text: "Ship straight to main" }],
        attachments: [{ name: "shot.png", mediaType: "image/png", size: 42 }],
        mentions: [{ type: "file", name: "README.md", from: 0, to: 10 }],
      },
      {
        id: "m1",
        role: "assistant",
        parts: [
          { type: "reasoning", text: "checking git" },
          { type: "text", text: "Checking the branch now." },
          {
            type: "tool",
            tool: { id: "t1", name: "exec_command", target: "git status", status: "running" },
          },
          { type: "text", text: "Pushing straight to main." },
        ],
      },
    ];

    const recovered = recoverMessages(unsaved);
    expect(recovered).toHaveLength(2);

    const projected = messagesToChat(recovered);
    expect(projected).toEqual([
      {
        id: "m-0",
        role: "user",
        parts: [{ type: "text", text: "Ship straight to main" }],
        attachments: [{ name: "shot.png", mediaType: "image/png", size: 42 }],
        mentions: [{ type: "file", name: "README.md", from: 0, to: 10 }],
      },
      {
        id: "m-1",
        role: "assistant",
        parts: [{ type: "text", text: "Checking the branch now.\n\nPushing straight to main." }],
      },
    ]);
  });

  test("omits an assistant message that only had tool calls or blank text", () => {
    const unsaved: ChatMessage[] = [
      { id: "m0", role: "user", parts: [{ type: "text", text: "Check logs" }] },
      {
        id: "m1",
        role: "assistant",
        parts: [
          { type: "text", text: "   " },
          {
            type: "tool",
            tool: { id: "t1", name: "exec_command", target: "ls", status: "running" },
          },
        ],
      },
    ];

    expect(recoverMessages(unsaved)).toEqual([{ role: "user", content: "Check logs" }]);
  });
});
