import { describe, expect, test } from "bun:test";
import type { Message } from "@anvia/core";

import { botMessagesToChat } from "../bot-projection";
import { createCodingAgent } from "../coding-agent";
import { projectToolCall } from "../tool-projection";
import { scriptedModel, text } from "../testing/scripted-model";
import { createGenerativeUiTools } from "./generative-ui";

describe("createGenerativeUiTools", () => {
  test("provides base @anvia/extensions presets, custom standalone tools, compose_ui, and optional prompt_form", () => {
    const withForm = createGenerativeUiTools({ interactiveForm: true });
    const names = withForm.map((tool) => tool.name);

    expect(names).toContain("show_chart");
    expect(names).toContain("show_table");
    expect(names).toContain("rich_chart");
    expect(names).toContain("comparison_matrix");
    expect(names).toContain("diagram");
    expect(names).toContain("interactive_calc");
    expect(names).toContain("variant_switcher");
    expect(names).toContain("html_preview");
    expect(names).toContain("compose_ui");
    expect(names).toContain("prompt_form");

    const withoutForm = createGenerativeUiTools({ interactiveForm: false });
    expect(withoutForm.map((tool) => tool.name)).not.toContain("prompt_form");
  });

  test("invokes onRender callback for bots and enforces the 256 KiB payload limit", async () => {
    const rendered: unknown[] = [];
    const tools = createGenerativeUiTools({
      interactiveForm: false,
      onRender: (ui) => {
        rendered.push(ui);
      },
    });
    const chartTool = tools.find((tool) => tool.name === "show_chart")!;
    await chartTool.call({
      kind: "bar",
      title: "Signups",
      labels: ["Jan", "Feb"],
      series: [{ label: "Users", values: [10, 20] }],
    });
    expect(rendered).toHaveLength(1);

    const previewTool = tools.find((tool) => tool.name === "html_preview")!;
    await expect(
      previewTool.call({
        title: "Huge",
        html: `<div>${"x".repeat(300 * 1024)}</div>`,
      }),
    ).rejects.toThrow("256 KiB");

    const formTools = createGenerativeUiTools({ interactiveForm: true });
    const formTool = formTools.find((tool) => tool.name === "prompt_form")!;
    expect(() =>
      formTool.parseInput?.({
        rootId: "root",
        nodes: [{ id: "root", kind: "text", text: "x".repeat(300 * 1024) }],
      }),
    ).toThrow("256 KiB");
  });

  test("prompt_form suspends a coding agent run with tool-response and resumes with submitted JSON", async () => {
    const model = scriptedModel([
      [
        {
          type: "tool-call",
          toolCallId: "f1",
          toolName: "prompt_form",
          input: {
            rootId: "root",
            data: { env: "staging" },
            nodes: [
              { id: "root", kind: "card", title: "Deploy", childIds: ["env", "go"] },
              {
                id: "env",
                kind: "select",
                name: "env",
                label: "Environment",
                bindPath: "/env",
                options: [
                  { label: "Staging", value: "staging" },
                  { label: "Production", value: "production" },
                ],
              },
              {
                id: "go",
                kind: "button",
                label: "Deploy",
                variant: "primary",
                action: { type: "submit_form" },
              },
            ],
          },
        },
      ],
      [text("Deploying to production.")],
    ]);
    const { agent } = createCodingAgent({ model, tools: [] });

    const first = agent.stream({ prompt: "deploy the app" });
    for await (const _event of first);
    const suspended = await first.result;

    if (suspended.type !== "interaction") {
      throw new Error(`expected interaction suspension, got ${suspended.type}`);
    }

    expect(suspended.interaction.type).toBe("tool-response");
    expect(suspended.interaction.toolName).toBe("prompt_form");

    const second = agent.stream({
      continuation: suspended.continuation,
      response: { type: "tool-response", output: { env: "production" } },
    });
    for await (const _event of second);
    const done = await second.result;
    expect(done.type).toBe("response");
  });

  test("projects generative UI tool calls on threads and bot chat reload", () => {
    const toolPart = projectToolCall({
      type: "tool-call",
      toolCallId: "ui-1",
      toolName: "compose_ui",
      input: {
        rootId: "root",
        nodes: [{ id: "root", kind: "card", title: "Metrics", childIds: [] }],
      },
    });

    expect(toolPart.target).toBe("Metrics");
    expect(toolPart.ui?.tool).toBe("compose_ui");
    expect(toolPart.ui?.interactive).toBeUndefined();

    const history: Message[] = [
      { role: "user", content: "[m-0] Show revenue" },
      {
        role: "assistant",
        content: [
          {
            type: "tool-call",
            toolCallId: "c1",
            toolName: "show_chart",
            input: {
              kind: "line",
              title: "Revenue",
              labels: ["Q1", "Q2"],
              series: [{ label: "ARR", values: [100, 180] }],
            },
          },
        ],
      },
      {
        role: "tool",
        content: [
          {
            type: "tool-result",
            toolCallId: "c1",
            toolName: "show_chart",
            output: { type: "text", value: "Rendered." },
          },
        ],
      },
    ];
    const chat = botMessagesToChat(history);
    expect(chat).toHaveLength(2);
    expect(chat[1]?.ui?.tool).toBe("show_chart");
  });
});
