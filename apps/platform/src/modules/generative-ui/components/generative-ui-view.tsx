import type { UIToolMessagePart } from "@anvia/client";
import type { JsonObject, JsonValue } from "@anvia/core";
import type { ComposedUIAction } from "@anvia/core/ui";
import {
  composeToolUIRenderers,
  createComposedUIRenderer,
  createToolUIRenderer,
  type ComposedComponentRendererMap,
  type ToolUIRendererMap,
} from "@anvia/react/ui";
import { composeUiTool, promptFormTool } from "@aven/generative-ui/catalog";
import {
  AVEN_COMPOSED_COMPONENTS,
  AVEN_PROMPT_FORM_COMPONENTS,
  AVEN_STANDALONE_UI_TOOLS,
} from "@aven/generative-ui/components";
import { IconMaximize } from "@tabler/icons-react";
import { Button } from "@aven/ui/button";
import { Dialog, DialogContent, DialogTitle } from "@aven/ui/dialog";
import { Spinner } from "@aven/ui/spinner";
import { cn } from "cn";
import { useCallback, useMemo, useState } from "react";

import { ActionTooltip } from "@/components/action-tooltip";

import {
  dispatchClientAction,
  formatSubmittedFormPrompt,
  useGenerativeUiHost,
} from "../hooks/use-generative-ui-host";
import type { GenerativeUiViewProps } from "../types";
import { RichChartView, ShowChartView } from "./charts";
import { CodeBlockView, DiffView, MarkdownBlockView } from "./code-views";
import {
  ComputedMetricView,
  DiagramView,
  HtmlPreviewView,
  InteractiveCalcView,
  SubmittedFormSummary,
  VariantSwitcherView,
} from "./custom-views";
import {
  AccordionView,
  CalloutView,
  ComparisonMatrixView,
  KvListView,
  MeterGroupView,
  ShowTableView,
  TimelineView,
} from "./data-views";
import { createAvenLayoutOverrides } from "./layout-overrides";

const COMPOSED_COMPONENT_RENDERERS: ComposedComponentRendererMap<typeof AVEN_COMPOSED_COMPONENTS> =
  {
    show_table: (props) => <ShowTableView input={props} />,
    rich_chart: (props) => <RichChartView input={props} />,
    comparison_matrix: (props) => <ComparisonMatrixView input={props} />,
    markdown_block: (props) => <MarkdownBlockView input={props} />,
    code_block: (props) => <CodeBlockView input={props} />,
    diff_view: (props) => <DiffView input={props} />,
    timeline: (props) => <TimelineView input={props} />,
    meter_group: (props) => <MeterGroupView input={props} />,
    accordion: (props) => <AccordionView input={props} />,
    kv_list: (props) => <KvListView input={props} />,
    callout: (props) => <CalloutView input={props} />,
    diagram: (props) => <DiagramView input={props} />,
    computed_metric: (props) => <ComputedMetricView input={props} />,
    html_preview: (props) => <HtmlPreviewView input={props} />,
  };

const PROMPT_FORM_COMPONENT_RENDERERS: ComposedComponentRendererMap<
  typeof AVEN_PROMPT_FORM_COMPONENTS
> = {
  callout: (props) => <CalloutView input={props} />,
  computed_metric: (props) => <ComputedMetricView input={props} />,
  markdown_block: (props) => <MarkdownBlockView input={props} />,
  kv_list: (props) => <KvListView input={props} />,
};

function renderStandaloneState<T>(
  state:
    | { status: "streaming" }
    | { status: "ready"; input: T }
    | { status: "complete"; input: T }
    | { status: "error"; error: { message: string } }
    | { status: "invalid"; error: { message: string } },
  render: (input: T) => React.ReactNode,
) {
  if (state.status === "streaming") {
    return (
      <div className="flex items-center gap-2 rounded-lg border border-dashed px-3.5 py-3 text-xs text-muted-foreground">
        <Spinner className="size-3.5" />
        <span>Building view…</span>
      </div>
    );
  }

  if (state.status === "error" || state.status === "invalid") {
    return (
      <div
        role="alert"
        className="rounded-lg border border-dashed px-3.5 py-2.5 text-xs text-muted-foreground"
      >
        Could not render UI: {state.error.message}
      </div>
    );
  }

  return render(state.input);
}

const STANDALONE_RENDERERS: ToolUIRendererMap<typeof AVEN_STANDALONE_UI_TOOLS> = {
  show_chart: (state) => renderStandaloneState(state, (input) => <ShowChartView input={input} />),
  show_table: (state) => renderStandaloneState(state, (input) => <ShowTableView input={input} />),
  rich_chart: (state) => renderStandaloneState(state, (input) => <RichChartView input={input} />),
  comparison_matrix: (state) =>
    renderStandaloneState(state, (input) => <ComparisonMatrixView input={input} />),
  diagram: (state) => renderStandaloneState(state, (input) => <DiagramView input={input} />),
  interactive_calc: (state) =>
    renderStandaloneState(state, (input) => <InteractiveCalcView input={input} />),
  variant_switcher: (state) =>
    renderStandaloneState(state, (input) => <VariantSwitcherView input={input} />),
  html_preview: (state) =>
    renderStandaloneState(state, (input) => <HtmlPreviewView input={input} />),
};

function toUiToolPart(props: GenerativeUiViewProps): UIToolMessagePart {
  const { toolCallId, ui, status, output } = props;

  if (ui.input === undefined && ui.partialInput !== undefined) {
    return {
      id: toolCallId,
      type: "tool",
      toolCallId,
      toolName: ui.tool,
      state: "input-streaming",
      input: ui.partialInput,
    };
  }

  if (status === "error") {
    return {
      id: toolCallId,
      type: "tool",
      toolCallId,
      toolName: ui.tool,
      state: "error",
      input: ui.input ?? {},
      error: {
        name: "ToolError",
        message: output ?? "Tool failed",
      },
    };
  }

  if (status === "done") {
    return {
      id: toolCallId,
      type: "tool",
      toolCallId,
      toolName: ui.tool,
      state: "output-available",
      input: ui.input ?? {},
      output: output ?? "",
    };
  }

  return {
    id: toolCallId,
    type: "tool",
    toolCallId,
    toolName: ui.tool,
    state: "input-available",
    input: ui.input ?? {},
  };
}

export function GenerativeUiView(props: GenerativeUiViewProps) {
  const { toolCallId, ui, status, output, compact } = props;
  const host = useGenerativeUiHost();
  const [expanded, setExpanded] = useState(false);
  const [submitting, setSubmitting] = useState(false);

  const isPromptForm = Boolean(ui.interactive);
  const isActiveForm = isPromptForm && host.activeFormToolCallId === toolCallId;
  const formLocked = isPromptForm && (!isActiveForm || status !== "running" || submitting);
  const controlsDisabled = !host.canInteract || formLocked;

  const handleAction = useCallback(
    (action: ComposedUIAction) => {
      if (action.type === "send_message") {
        if (host.canInteract && host.onSendMessage) void host.onSendMessage(action.prompt);

        return;
      }

      if (action.type === "client_action") dispatchClientAction(host, action);
    },
    [host],
  );

  const handleComposedSubmit = useCallback(
    (values: Record<string, JsonValue>) => {
      if (!host.canInteract || !host.onSendMessage) return;

      void host.onSendMessage(formatSubmittedFormPrompt(values));
    },
    [host],
  );

  const handlePromptFormSubmit = useCallback(
    async (values: Record<string, JsonValue>, data: JsonObject) => {
      if (!isActiveForm || !host.canInteract || !host.onRespondForm || submitting) return;

      setSubmitting(true);
      try {
        await host.onRespondForm(values, data);
      } finally {
        setSubmitting(false);
      }
    },
    [host, isActiveForm, submitting],
  );

  const renderer = useMemo(() => {
    const layouts = createAvenLayoutOverrides({ disabled: controlsDisabled });
    const errorFallback = (error: Error, reset: () => void) => (
      <div
        role="alert"
        className="flex items-center justify-between gap-2 rounded-lg border border-dashed px-3.5 py-2.5 text-xs text-muted-foreground"
      >
        <span>Widget error: {error.message}</span>
        <Button type="button" size="xs" variant="ghost" onClick={reset}>
          Retry
        </Button>
      </div>
    );
    const loading = () => (
      <div className="flex items-center gap-2 rounded-lg border border-dashed px-3.5 py-3 text-xs text-muted-foreground">
        <Spinner className="size-3.5" />
        <span>Building interactive view…</span>
      </div>
    );

    const standalone = createToolUIRenderer(AVEN_STANDALONE_UI_TOOLS, STANDALONE_RENDERERS, {
      errorBoundary: true,
      errorFallback,
    });
    const composed = createComposedUIRenderer(
      composeUiTool,
      AVEN_COMPOSED_COMPONENTS,
      COMPOSED_COMPONENT_RENDERERS,
      {
        layouts,
        toolOutputs: host.toolOutputs,
        progressive: true,
        errorBoundary: true,
        errorFallback,
        loading,
        onAction: (action) => handleAction(action),
        onSubmitForm: (values) => handleComposedSubmit(values),
      },
    );
    const interactiveForm = createComposedUIRenderer(
      promptFormTool,
      AVEN_PROMPT_FORM_COMPONENTS,
      PROMPT_FORM_COMPONENT_RENDERERS,
      {
        layouts,
        toolOutputs: host.toolOutputs,
        progressive: true,
        errorBoundary: true,
        errorFallback,
        loading,
        onAction: (action) => handleAction(action),
        onSubmitForm: (values, data) => {
          void handlePromptFormSubmit(values, data);
        },
      },
    );

    return composeToolUIRenderers(standalone, composed, interactiveForm);
  }, [
    controlsDisabled,
    handleAction,
    handleComposedSubmit,
    handlePromptFormSubmit,
    host.toolOutputs,
  ]);

  const part = useMemo(
    () => toUiToolPart({ toolCallId, ui, status, output }),
    [output, status, toolCallId, ui],
  );
  const content = renderer(part);

  if (content === null || content === undefined) return null;

  return (
    <div
      className={cn("group/genui relative flex min-w-0 flex-col gap-2", compact && "max-w-full")}
      data-role="generative-ui"
      data-tool={ui.tool}
    >
      {content}
      {isActiveForm && host.canInteract && host.onDeclineForm && (
        <div className="flex items-center justify-between gap-2 px-1 text-xs text-muted-foreground">
          <span>Fill out the form above to continue the run.</span>
          <Button
            type="button"
            size="xs"
            variant="ghost"
            disabled={submitting}
            onClick={() => void host.onDeclineForm?.()}
          >
            Skip
          </Button>
        </div>
      )}
      {isPromptForm && status === "done" && output && <SubmittedFormSummary output={output} />}
      {!compact && part.state !== "input-streaming" && (
        <ActionTooltip label="Expand fullscreen">
          <Button
            type="button"
            variant="ghost"
            size="icon-xs"
            aria-label="Expand interactive view"
            onClick={() => setExpanded(true)}
            className="absolute top-2 right-2 opacity-0 transition-opacity group-hover/genui:opacity-100 focus-visible:opacity-100"
          >
            <IconMaximize className="size-3.5" />
          </Button>
        </ActionTooltip>
      )}
      <Dialog open={expanded} onOpenChange={setExpanded}>
        <DialogContent className="max-h-[88vh] w-[92vw] max-w-5xl overflow-y-auto p-5 sm:max-w-5xl">
          <DialogTitle className="sr-only">Expanded interactive view</DialogTitle>
          {expanded && content}
        </DialogContent>
      </Dialog>
    </div>
  );
}
