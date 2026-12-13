import { describe, expect, test } from "bun:test";

import { answerableInteractiveForm, applyEvent } from "./events";
import type { ChatMessage, RunEvent } from "./types";
import { parseRuntimeFrame } from "./wire/frames";

describe("generative UI events and wire frames", () => {
  test("accumulates tool_ui_delta chunks and replaces with final tool_start", () => {
    const events: RunEvent[] = [
      { type: "run_start", prompt: "show a dashboard" },
      { type: "tool_ui_delta", id: "u1", name: "compose_ui", delta: '{"rootId":"r",' },
      { type: "tool_ui_delta", id: "u1", name: "compose_ui", delta: '"nodes":[]}' },
    ];
    let messages: ChatMessage[] = [];
    for (const event of events) messages = applyEvent(messages, event);

    const streamingPart = messages[1]?.parts[0];
    expect(streamingPart?.type).toBe("tool");

    if (streamingPart?.type === "tool") {
      expect(streamingPart.tool.ui?.partialInput).toBe('{"rootId":"r","nodes":[]}');
    }

    messages = applyEvent(messages, {
      type: "tool_start",
      tool: {
        id: "u1",
        name: "compose_ui",
        target: "Dashboard",
        status: "running",
        ui: { tool: "compose_ui", input: { rootId: "r", nodes: [] } },
      },
    });
    expect(messages[1]?.parts).toHaveLength(1);
    const readyPart = messages[1]?.parts[0];

    if (readyPart?.type === "tool") {
      expect(readyPart.tool.target).toBe("Dashboard");
      expect(readyPart.tool.ui?.partialInput).toBeUndefined();
    }
  });

  test("keeps running interactive prompt_form open across done so user can submit", () => {
    const events: RunEvent[] = [
      { type: "run_start", prompt: "configure deploy" },
      {
        type: "tool_start",
        tool: {
          id: "f1",
          name: "prompt_form",
          target: "Deploy",
          status: "running",
          ui: { tool: "prompt_form", input: { rootId: "r", nodes: [] }, interactive: true },
        },
      },
      { type: "done" },
    ];
    const messages = events.reduce(applyEvent, [] as ChatMessage[]);
    const pending = answerableInteractiveForm(messages, false, false);
    expect(pending?.id).toBe("f1");
    expect(answerableInteractiveForm(messages, true, false)).toBeUndefined();

    const finished = applyEvent(messages, {
      type: "tool_end",
      id: "f1",
      status: "done",
      output: '{"env":"prod"}',
    });
    expect(answerableInteractiveForm(finished, false, false)).toBeUndefined();
  });

  test("validates tool_ui_delta and bot.say with ui on the runtime wire", () => {
    const delta = parseRuntimeFrame(
      JSON.stringify({
        type: "run.event",
        runId: "r1",
        seq: 1,
        event: { type: "tool_ui_delta", id: "u1", name: "compose_ui", delta: '{"rootId":"r"}' },
      }),
    );
    expect(delta?.type).toBe("run.event");

    const botUi = parseRuntimeFrame(
      JSON.stringify({
        type: "bot.say",
        replyId: "rep-1",
        text: "",
        ui: { tool: "show_chart", input: { kind: "bar", title: "X", series: [] } },
      }),
    );
    expect(botUi?.type).toBe("bot.say");

    const emptyBotSay = parseRuntimeFrame(
      JSON.stringify({ type: "bot.say", replyId: "rep-1", text: "" }),
    );
    expect(emptyBotSay).toBeNull();
  });
});
