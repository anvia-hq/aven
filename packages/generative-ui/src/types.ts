export type FormulaFormat = "number" | "currency" | "percent" | "compact" | "plain";

export type FormulaVarValue = number | string | boolean | null | undefined;

export type HtmlPreviewDocumentOptions = {
  html: string;
  token: string;
  dark?: boolean;
  themeVars?: Record<string, string>;
};

export type UiClientActionName =
  | "open_file"
  | "open_changes"
  | "copy_text"
  | "open_port"
  | "export_data";

export type UiTone = "neutral" | "info" | "success" | "warning" | "danger";

export type GenerativeUiToolName =
  | "show_chart"
  | "show_table"
  | "rich_chart"
  | "comparison_matrix"
  | "markdown_block"
  | "code_block"
  | "diff_view"
  | "timeline"
  | "meter_group"
  | "accordion"
  | "kv_list"
  | "callout"
  | "diagram"
  | "computed_metric"
  | "interactive_calc"
  | "variant_switcher"
  | "html_preview"
  | "compose_ui"
  | "prompt_form";
