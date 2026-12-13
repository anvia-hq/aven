import type { AnyTool, JsonValue } from "@anvia/core";
import {
  createComposeUITool,
  createUITool,
  DEFAULT_UI_TOOL_ACKNOWLEDGEMENT,
  type UIToolDefinition,
} from "@anvia/core/ui";
import { ui as anviaUiToolkit } from "@anvia/extensions/tools/ui";
import {
  COMPOSE_UI_TOOL_NAME,
  composeUiTool,
  MAX_UI_PAYLOAD_BYTES,
  PROMPT_FORM_TOOL_NAME,
  promptFormTool,
} from "@aven/generative-ui/catalog";
import { AVEN_STANDALONE_UI_TOOLS } from "@aven/generative-ui/components";
import type { ToolUiPayload } from "@aven/protocol/types";

const EXTENSION_UI_NAMES = new Set(["show_chart", "show_table"]);

export function assertUiPayloadLimit(name: string, input: unknown) {
  const bytes = new TextEncoder().encode(JSON.stringify(input) ?? "").byteLength;

  if (bytes > MAX_UI_PAYLOAD_BYTES) {
    throw new Error(
      `${name} payload is ${bytes} bytes; generative UI payloads up to ${MAX_UI_PAYLOAD_BYTES / 1024} KiB are allowed`,
    );
  }
}

function wrapDisplayTool(
  tool: AnyTool,
  onRender?: (ui: ToolUiPayload) => void | Promise<void>,
): AnyTool {
  const originalCall = tool.call.bind(tool);
  return {
    ...tool,
    async call(input, context) {
      assertUiPayloadLimit(tool.name, input);
      const output = await originalCall(input, context);

      if (onRender) {
        await onRender({
          tool: tool.name,
          input: input as JsonValue,
        });
      }

      return output;
    },
  };
}

export function createGenerativeUiTools(
  options: {
    interactiveForm?: boolean;
    onRender?: (ui: ToolUiPayload) => void | Promise<void>;
  } = {},
): readonly AnyTool[] {
  const baseToolkit = anviaUiToolkit({ compose: false });
  const baseTools = baseToolkit.tools.map((tool) => wrapDisplayTool(tool, options.onRender));

  const customStandalone = AVEN_STANDALONE_UI_TOOLS.flatMap((definition) => {
    if (EXTENSION_UI_NAMES.has(definition.name)) return [];

    return [
      wrapDisplayTool(
        createUITool(
          definition as UIToolDefinition<string, typeof definition.inputSchema, undefined>,
          {
            handler: () => DEFAULT_UI_TOOL_ACKNOWLEDGEMENT,
          },
        ),
        options.onRender,
      ),
    ];
  });

  const compose = wrapDisplayTool(createComposeUITool(composeUiTool), options.onRender);
  const tools: AnyTool[] = [...baseTools, ...customStandalone, compose];

  if (options.interactiveForm) {
    const formTool = createComposeUITool(promptFormTool, { requiresResponse: true });
    const originalParse = formTool.parseInput?.bind(formTool);
    tools.push({
      ...formTool,
      parseInput(input) {
        assertUiPayloadLimit(formTool.name, input);
        return originalParse ? originalParse(input) : input;
      },
    });
  }

  return tools;
}

export function generativeUiInstructions(
  options: {
    interactiveForm?: boolean;
    includeFileActions?: boolean;
  } = {},
) {
  const actionsLine = options.includeFileActions
    ? `- Wire real actions into buttons: { type: "send_message", prompt } sends a follow-up prompt when clicked, { type: "client_action", name: "open_file" | "open_changes" | "copy_text" | "open_port" | "export_data", payload } interacts with Aven directly (for example opening a file in the Files panel), and { type: "submit_form" } validates and submits inputs.`
    : `- Wire real actions into buttons: { type: "send_message", prompt } sends a follow-up prompt when clicked, { type: "client_action", name: "copy_text" | "export_data", payload } copies or exports data, and { type: "submit_form" } validates and submits inputs.`;
  const formLine = options.interactiveForm
    ? `\n- When you need structured multi-field configuration or validated inputs before continuing, call ${PROMPT_FORM_TOOL_NAME} with a submit_form button: the run pauses and resumes automatically with the submitted JSON values.`
    : "";

  return `<generative_ui>
- When the user asks to show something interactively or as an interactive UI, or when information is better explored visually than read as prose, render inline UI in the conversation with the generative UI tools (never write standalone HTML files to /workspace for show_artifact, and do not substitute a dev server + open_browser unless the user asked to run/preview the live app):
  - Native structured views: show_chart (line/bar), show_table (sortable/searchable table), rich_chart (area, stacked_bar, pie, donut, scatter, radar, composed), comparison_matrix, diagram (Mermaid flowcharts/sequence/ER/state diagrams), and interactive_calc (live sliders, toggles, selects, and formula outputs).
  - Multi-widget custom screens & dashboards: call ${COMPOSE_UI_TOOL_NAME} with flat ID-referenced layout/form nodes (stack, grid, card, text, metric, badge, divider, tabs, list, button, input, select, checkbox) and embed rich components (show_table, rich_chart, comparison_matrix, markdown_block, code_block, diff_view, timeline, meter_group, accordion, kv_list, callout, diagram, computed_metric, html_preview).
  - Live HTML/CSS/JS UI prototypes & web redesigns: use variant_switcher (with previewHtml per variant and one-click Apply buttons) or html_preview (standalone or embedded inside ${COMPOSE_UI_TOOL_NAME} tabs) to render real interactive HTML/CSS/JS inside a sandboxed inline frame — with real hover states, transitions, dark/light toggles, and responsive styles instead of hand-drawn SVGs. Keep all CSS/JS inline with zero external network requests, use white-space: nowrap on nav items/buttons so labels never wrap awkwardly, and include clean visual framing (e.g. subtle page context below a header). Aven injects theme vars (--aven-background, --aven-foreground, --aven-card, --aven-muted, --aven-muted-foreground, --aven-border, --aven-primary, --aven-primary-foreground, --aven-accent, --aven-radius), auto-fits desktop overflow cleanly, auto-sizes height, and exposes window.aven.sendMessage(prompt) for in-frame Apply buttons.
- For UI redesigns, layout explorations, or design proposals where the user says "show me interactively" / "show me options" / "redesign X and show me as interactive UI":
  - First read the existing component, its styles, theme tokens, and config in the repo so your prototypes faithfully reflect the real component's content, links, copy, actions, color palette, typography, and constraints (never invent generic placeholder labels or ignore the repo's design system).
  - Present 2-4 concrete clickable HTML/CSS directions inline first using variant_switcher (with previewHtml) or ${COMPOSE_UI_TOOL_NAME} + html_preview BEFORE editing source files or starting a dev server — then apply the direction the user picks.${formLine}
- Use { "$path": "/key" } and bindPath on inputs/selects/checkboxes for live reactive state (including computed_metric formulas), and { "$refToolCallId": "<id>", "path": "/..." } to bind prior tool outputs without repeating large data arrays.
${actionsLine}
- Do not repeat the full rendered chart, table, or widget data in text afterwards: add at most a sentence or two of key takeaways.
</generative_ui>`;
}

export { COMPOSE_UI_TOOL_NAME, PROMPT_FORM_TOOL_NAME };
