import { defineComposeUITool } from "@anvia/core/ui";
import { z } from "zod";

import {
  AVEN_COMPOSED_COMPONENTS,
  AVEN_PROMPT_FORM_COMPONENTS,
  AVEN_STANDALONE_UI_TOOLS,
} from "./components";
import type { GenerativeUiToolName } from "./types";

export const COMPOSE_UI_TOOL_NAME = "compose_ui" as const;
export const PROMPT_FORM_TOOL_NAME = "prompt_form" as const;
export const COMPOSE_UI_MAX_DEPTH = 8;
export const COMPOSE_UI_MAX_NODES = 100;
export const MAX_UI_PAYLOAD_BYTES = 256 * 1024;

export const composeUiTool = defineComposeUITool({
  name: COMPOSE_UI_TOOL_NAME,
  description:
    'Compose a custom multi-widget interactive UI layout from flat ID-referenced nodes (stack, grid, card, text, metric, badge, divider, tabs, list, button, input, select, checkbox) plus rich embedded components (show_table, rich_chart, comparison_matrix, markdown_block, code_block, diff_view, timeline, meter_group, accordion, kv_list, callout, diagram, computed_metric, html_preview). Use { "$path": "/key" } to bind fields from data, bindPath on inputs/selects/checkboxes for live reactive updates, { "$refToolCallId": "<id>", "path": "/..." } to reference prior tool outputs, and button actions ({ type: "send_message", prompt }, { type: "client_action", name: "open_file" | "open_changes" | "copy_text" | "open_port" | "export_data", payload }, { type: "submit_form" }).',
  components: AVEN_COMPOSED_COMPONENTS,
  maxDepth: COMPOSE_UI_MAX_DEPTH,
  maxNodes: COMPOSE_UI_MAX_NODES,
});

export const promptFormOutputSchema = z.record(z.string(), z.unknown());

export const promptFormTool = defineComposeUITool({
  name: PROMPT_FORM_TOOL_NAME,
  description:
    'Pause the run and present a custom interactive multi-field form (inputs, selects, checkboxes, tabs, validation checks, metrics, previews) and wait for the person to submit it. Include a button with action { type: "submit_form" }. The run resumes automatically with their submitted form values as JSON.',
  components: AVEN_PROMPT_FORM_COMPONENTS,
  outputSchema: promptFormOutputSchema,
  maxDepth: COMPOSE_UI_MAX_DEPTH,
  maxNodes: COMPOSE_UI_MAX_NODES,
  examples: [
    {
      input: {
        rootId: "root",
        data: { env: "staging", replicas: "2", dryRun: true },
        nodes: [
          {
            id: "root",
            kind: "card",
            title: "Deployment configuration",
            subtitle: "Confirm settings before deploying",
            childIds: ["env", "replicas", "dryRun", "submit"],
          },
          {
            id: "env",
            kind: "select",
            name: "env",
            label: "Target environment",
            bindPath: "/env",
            options: [
              { label: "Staging", value: "staging" },
              { label: "Production", value: "production" },
            ],
          },
          {
            id: "replicas",
            kind: "input",
            name: "replicas",
            label: "Replicas",
            inputType: "number",
            bindPath: "/replicas",
            checks: [{ rule: "required" }, { rule: "min", value: 1 }, { rule: "max", value: 20 }],
          },
          {
            id: "dryRun",
            kind: "checkbox",
            name: "dryRun",
            label: "Run dry-run check first",
            bindPath: "/dryRun",
          },
          {
            id: "submit",
            kind: "button",
            label: "Continue with these settings",
            variant: "primary",
            action: { type: "submit_form" },
          },
        ],
      },
      note: "Interactive validated form that suspends the run until submitted.",
    },
  ],
});

export const GENERATIVE_UI_TOOL_NAMES = new Set<string>([
  ...AVEN_STANDALONE_UI_TOOLS.map((tool) => tool.name),
  COMPOSE_UI_TOOL_NAME,
  PROMPT_FORM_TOOL_NAME,
]);

export function isGenerativeUiToolName(name: string): name is GenerativeUiToolName {
  return GENERATIVE_UI_TOOL_NAMES.has(name);
}

export function isInteractiveFormToolName(name: string): boolean {
  return name === PROMPT_FORM_TOOL_NAME;
}

function asRecord(value: unknown): Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : {};
}

export function uiToolTarget(name: string, input: unknown): string {
  const args = asRecord(input);

  if (typeof args.title === "string" && args.title.trim()) return args.title.trim();

  if (name === COMPOSE_UI_TOOL_NAME || name === PROMPT_FORM_TOOL_NAME) {
    const nodes = Array.isArray(args.nodes) ? args.nodes : [];
    const rootId = typeof args.rootId === "string" ? args.rootId : undefined;
    const root = nodes.find((entry) => asRecord(entry).id === rootId);
    const rootRecord = asRecord(root);

    if (typeof rootRecord.title === "string" && rootRecord.title.trim()) {
      return rootRecord.title.trim();
    }

    for (const node of nodes) {
      const record = asRecord(node);

      if (typeof record.title === "string" && record.title.trim()) return record.title.trim();

      if (
        record.kind === "text" &&
        record.variant === "heading" &&
        typeof record.text === "string"
      ) {
        return record.text.trim();
      }
    }

    return name === PROMPT_FORM_TOOL_NAME ? "Interactive form" : "Interactive view";
  }

  if (name === "diagram") return "Diagram";

  if (name === "html_preview") return "Interactive preview";

  if (name === "show_table") return "Table";

  if (name === "show_chart" || name === "rich_chart") return "Chart";

  if (name === "comparison_matrix") return "Comparison";

  if (name === "interactive_calc") return "Calculator";

  if (name === "variant_switcher") return "Design variants";

  return name;
}
