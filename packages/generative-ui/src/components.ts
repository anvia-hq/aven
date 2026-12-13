import { defineUITool, showChart, showTable } from "@anvia/core/ui";
import { z } from "zod";

const dataPathBindingSchema = z.object({ $path: z.string().min(1) });
const computedVarSchema = z.union([
  z.number(),
  z.string(),
  z.boolean(),
  z.null(),
  dataPathBindingSchema,
]);
const scalarValueSchema = z.union([z.number(), z.string()]);

const toneSchema = z.enum(["neutral", "info", "success", "warning", "danger"]);

export { showChart, showTable };

export const richChart = defineUITool({
  name: "rich_chart",
  description:
    "Show an interactive chart (area, bar, stacked_bar, line, pie, donut, scatter, radar, or composed bar+line) with hover tooltips, legend toggles, unit formatting, and optional reference line.",
  inputSchema: z.object({
    kind: z.enum([
      "area",
      "bar",
      "stacked_bar",
      "line",
      "pie",
      "donut",
      "scatter",
      "radar",
      "composed",
    ]),
    title: z.string().min(1),
    subtitle: z.string().optional(),
    labels: z.array(z.string()).optional(),
    series: z
      .array(
        z.object({
          label: z.string().min(1),
          values: z.array(z.number()),
          xValues: z.array(z.number()).optional(),
          kind: z.enum(["line", "bar", "area"]).optional(),
          color: z.enum(["chart-1", "chart-2", "chart-3", "chart-4", "chart-5"]).optional(),
        }),
      )
      .min(1),
    prefix: z.string().optional(),
    suffix: z.string().optional(),
    referenceLine: z
      .object({
        value: z.number(),
        label: z.string().optional(),
      })
      .optional(),
    height: z.number().int().min(160).max(520).optional(),
  }),
});

export type RichChartInput = z.output<typeof richChart.inputSchema>;

const comparisonCellSchema = z.union([
  z.string(),
  z.number(),
  z.boolean(),
  z.null(),
  z.object({
    text: z.string(),
    tone: toneSchema.optional(),
    status: z.enum(["yes", "no", "partial"]).optional(),
  }),
]);

export const comparisonMatrix = defineUITool({
  name: "comparison_matrix",
  description:
    "Show a structured side-by-side comparison matrix for options, libraries, plans, or designs, with highlighted recommended column and optional action buttons per option.",
  inputSchema: z.object({
    title: z.string().min(1).optional(),
    subtitle: z.string().optional(),
    columns: z
      .array(
        z.object({
          id: z.string().min(1),
          label: z.string().min(1),
          subtitle: z.string().optional(),
          badge: z.string().optional(),
          highlight: z.boolean().optional(),
          actionLabel: z.string().optional(),
          actionPrompt: z.string().optional(),
        }),
      )
      .min(2)
      .max(6),
    rows: z
      .array(
        z.object({
          feature: z.string().min(1),
          category: z.string().optional(),
          values: z.record(z.string(), comparisonCellSchema),
        }),
      )
      .min(1),
  }),
});

export type ComparisonMatrixInput = z.output<typeof comparisonMatrix.inputSchema>;

export const markdownBlock = defineUITool({
  name: "markdown_block",
  description:
    "Render rich GitHub-flavored Markdown (lists, inline code, links, emphasis) inside a composed UI layout.",
  inputSchema: z.object({
    content: z.string(),
    compact: z.boolean().optional(),
  }),
});

export type MarkdownBlockInput = z.output<typeof markdownBlock.inputSchema>;

export const codeBlock = defineUITool({
  name: "code_block",
  description:
    "Render syntax-highlighted source code with copy button and optional Open in Files action.",
  inputSchema: z.object({
    code: z.string(),
    language: z.string().optional(),
    filename: z.string().optional(),
    openFilePath: z.string().optional(),
  }),
});

export type CodeBlockInput = z.output<typeof codeBlock.inputSchema>;

export const diffView = defineUITool({
  name: "diff_view",
  description: "Render a side-by-side or unified code diff comparing old and new snippets.",
  inputSchema: z.object({
    filename: z.string().optional(),
    oldLabel: z.string().optional(),
    newLabel: z.string().optional(),
    oldCode: z.string(),
    newCode: z.string(),
    openFilePath: z.string().optional(),
  }),
});

export type DiffViewInput = z.output<typeof diffView.inputSchema>;

export const timeline = defineUITool({
  name: "timeline",
  description:
    "Show an ordered timeline or multi-step progression with status markers, timestamps, and expandable details.",
  inputSchema: z.object({
    title: z.string().optional(),
    items: z
      .array(
        z.object({
          id: z.string().optional(),
          title: z.string().min(1),
          subtitle: z.string().optional(),
          detail: z.string().optional(),
          timestamp: z.string().optional(),
          status: z.enum(["done", "active", "pending", "error"]).optional(),
        }),
      )
      .min(1),
  }),
});

export type TimelineInput = z.output<typeof timeline.inputSchema>;

export const meterGroup = defineUITool({
  name: "meter_group",
  description:
    "Show quantitative bars or vertical stick gauges for resource usage, benchmarks, quotas, or scorecards.",
  inputSchema: z.object({
    title: z.string().optional(),
    variant: z.enum(["bars", "sticks"]).optional(),
    items: z
      .array(
        z.object({
          label: z.string().min(1),
          value: scalarValueSchema,
          max: z.number().positive().optional(),
          display: z.string().optional(),
          detail: z.string().optional(),
          tone: toneSchema.optional(),
        }),
      )
      .min(1),
  }),
});

export type MeterGroupInput = z.output<typeof meterGroup.inputSchema>;

export const accordion = defineUITool({
  name: "accordion",
  description: "Show collapsible sections for progressive disclosure of detailed notes or specs.",
  inputSchema: z.object({
    items: z
      .array(
        z.object({
          id: z.string().min(1),
          title: z.string().min(1),
          subtitle: z.string().optional(),
          badge: z.string().optional(),
          content: z.string(),
          defaultOpen: z.boolean().optional(),
        }),
      )
      .min(1),
  }),
});

export type AccordionInput = z.output<typeof accordion.inputSchema>;

export const kvList = defineUITool({
  name: "kv_list",
  description:
    "Show a clean key-value metadata grid for specs, config, or inspection details with optional copy buttons.",
  inputSchema: z.object({
    title: z.string().optional(),
    columns: z.union([z.literal(1), z.literal(2)]).optional(),
    items: z
      .array(
        z.object({
          label: z.string().min(1),
          value: scalarValueSchema,
          copyable: z.boolean().optional(),
          mono: z.boolean().optional(),
          tone: toneSchema.optional(),
        }),
      )
      .min(1),
  }),
});

export type KvListInput = z.output<typeof kvList.inputSchema>;

export const callout = defineUITool({
  name: "callout",
  description: "Show a highlighted callout banner for key takeaways, warnings, or caveats.",
  inputSchema: z.object({
    title: z.string().optional(),
    body: z.string(),
    tone: toneSchema.optional(),
  }),
});

export type CalloutInput = z.output<typeof callout.inputSchema>;

export const diagram = defineUITool({
  name: "diagram",
  description:
    "Render an interactive Mermaid diagram (flowchart, sequenceDiagram, stateDiagram-v2, erDiagram, classDiagram, gantt, mindmap, pie) with pan, zoom, and source toggle.",
  inputSchema: z.object({
    title: z.string().optional(),
    caption: z.string().optional(),
    code: z.string().min(1),
  }),
});

export type DiagramInput = z.output<typeof diagram.inputSchema>;

export const computedMetric = defineUITool({
  name: "computed_metric",
  description:
    "Evaluate a live mathematical formula from bound dataModel values (supports + - * / % ^, comparisons, ternary ? :, min/max/abs/round/floor/ceil/sqrt/pow/clamp/if/sum/avg) and display the formatted KPI.",
  inputSchema: z.object({
    label: z.string(),
    formula: z.string().min(1),
    vars: z.record(z.string(), computedVarSchema),
    format: z.enum(["number", "currency", "percent", "compact", "plain"]).optional(),
    decimals: z.number().int().min(0).max(6).optional(),
    currency: z.string().optional(),
    prefix: z.string().optional(),
    suffix: z.string().optional(),
    caption: z.string().optional(),
    trend: z.enum(["up", "down", "neutral"]).optional(),
  }),
});

export type ComputedMetricInput = z.output<typeof computedMetric.inputSchema>;

const calcControlSchema = z.discriminatedUnion("kind", [
  z.object({
    kind: z.literal("slider"),
    name: z.string().min(1),
    label: z.string().min(1),
    min: z.number(),
    max: z.number(),
    step: z.number().positive().optional(),
    defaultValue: z.number(),
    prefix: z.string().optional(),
    suffix: z.string().optional(),
  }),
  z.object({
    kind: z.literal("number"),
    name: z.string().min(1),
    label: z.string().min(1),
    min: z.number().optional(),
    max: z.number().optional(),
    step: z.number().positive().optional(),
    defaultValue: z.number(),
    prefix: z.string().optional(),
    suffix: z.string().optional(),
  }),
  z.object({
    kind: z.literal("toggle"),
    name: z.string().min(1),
    label: z.string().min(1),
    description: z.string().optional(),
    defaultChecked: z.boolean().optional(),
  }),
  z.object({
    kind: z.literal("select"),
    name: z.string().min(1),
    label: z.string().min(1),
    options: z
      .array(
        z.object({
          label: z.string().min(1),
          value: z.number(),
        }),
      )
      .min(1),
    defaultValue: z.number(),
  }),
]);

export const interactiveCalc = defineUITool({
  name: "interactive_calc",
  description:
    "Build an interactive calculator, pricing estimator, or parameter simulator with sliders, numeric inputs, toggles, selects, live formula outputs, optional breakdown bars, and an optional Apply action that sends chosen parameters back to the conversation.",
  inputSchema: z.object({
    title: z.string().min(1),
    subtitle: z.string().optional(),
    controls: z.array(calcControlSchema).min(1).max(16),
    outputs: z
      .array(
        z.object({
          label: z.string().min(1),
          formula: z.string().min(1),
          format: z.enum(["number", "currency", "percent", "compact", "plain"]).optional(),
          decimals: z.number().int().min(0).max(6).optional(),
          currency: z.string().optional(),
          prefix: z.string().optional(),
          suffix: z.string().optional(),
          highlight: z.boolean().optional(),
          barMaxFormula: z.string().optional(),
          tone: toneSchema.optional(),
        }),
      )
      .min(1)
      .max(12),
    presets: z
      .array(
        z.object({
          label: z.string().min(1),
          values: z.record(z.string(), z.union([z.number(), z.boolean()])),
        }),
      )
      .optional(),
    applyAction: z
      .object({
        label: z.string().min(1),
        promptTemplate: z.string().min(1),
      })
      .optional(),
  }),
});

export type InteractiveCalcInput = z.output<typeof interactiveCalc.inputSchema>;

export const variantSwitcher = defineUITool({
  name: "variant_switcher",
  description:
    "Present multiple UI, design, or implementation variants behind an interactive segmented switcher or side-by-side grid, each with optional live HTML/CSS preview, markdown description, code preview, pros/cons, and a one-click Choose button that tells the agent which option to apply.",
  inputSchema: z.object({
    title: z.string().min(1),
    subtitle: z.string().optional(),
    layout: z.enum(["tabs", "side_by_side"]).optional(),
    defaultVariantId: z.string().optional(),
    variants: z
      .array(
        z.object({
          id: z.string().min(1),
          label: z.string().min(1),
          badge: z.string().optional(),
          summary: z.string().optional(),
          previewHtml: z.string().optional(),
          previewHeight: z.number().int().min(120).max(900).optional(),
          previewMarkdown: z.string().optional(),
          code: z.string().optional(),
          codeLanguage: z.string().optional(),
          pros: z.array(z.string()).optional(),
          cons: z.array(z.string()).optional(),
          applyLabel: z.string().optional(),
          applyPrompt: z.string().optional(),
        }),
      )
      .min(2)
      .max(6),
  }),
});

export type VariantSwitcherInput = z.output<typeof variantSwitcher.inputSchema>;

export const htmlPreview = defineUITool({
  name: "html_preview",
  description:
    "Render a self-contained live interactive HTML/CSS/JS UI prototype or bespoke visual (navbar redesign, card/hero layout, hover states, responsive toggle, interactive demo) inside a sandboxed inline frame. Keep all CSS and JS inline with zero external network requests. Aven injects theme CSS variables (--aven-background, --aven-foreground, --aven-card, --aven-muted, --aven-muted-foreground, --aven-border, --aven-primary, --aven-primary-foreground, --aven-accent, --aven-radius), auto-sizes height, and provides window.aven.sendMessage(prompt) to trigger follow-up actions in the thread.",
  inputSchema: z.object({
    title: z.string().optional(),
    caption: z.string().optional(),
    html: z.string().min(1),
    height: z.number().int().min(120).max(900).optional(),
  }),
});

export type HtmlPreviewInput = z.output<typeof htmlPreview.inputSchema>;

export const AVEN_COMPOSED_COMPONENTS = [
  showTable,
  richChart,
  comparisonMatrix,
  markdownBlock,
  codeBlock,
  diffView,
  timeline,
  meterGroup,
  accordion,
  kvList,
  callout,
  diagram,
  computedMetric,
  htmlPreview,
] as const;

export const AVEN_PROMPT_FORM_COMPONENTS = [
  callout,
  computedMetric,
  markdownBlock,
  kvList,
] as const;

export const AVEN_STANDALONE_UI_TOOLS = [
  showChart,
  showTable,
  richChart,
  comparisonMatrix,
  diagram,
  interactiveCalc,
  variantSwitcher,
  htmlPreview,
] as const;
