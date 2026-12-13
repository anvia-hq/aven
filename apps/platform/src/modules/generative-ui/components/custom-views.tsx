import type {
  ComputedMetricInput,
  DiagramInput,
  HtmlPreviewInput,
  InteractiveCalcInput,
  VariantSwitcherInput,
} from "@aven/generative-ui/components";
import {
  evaluateFormula,
  formatFormulaValue,
  interpolatePromptTemplate,
} from "@aven/generative-ui/formula";
import type { FormulaVarValue } from "@aven/generative-ui/types";
import {
  IconArrowDownRight,
  IconArrowUpRight,
  IconCheck,
  IconCode,
  IconCopy,
  IconMinus,
  IconPlus,
  IconRefresh,
  IconX,
  IconZoomIn,
  IconZoomOut,
} from "@tabler/icons-react";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { copyToClipboard } from "@aven/ui/clipboard";
import { Input } from "@aven/ui/input";
import { Label } from "@aven/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";
import { Slider } from "@aven/ui/slider";
import { Spinner } from "@aven/ui/spinner";
import { Switch } from "@aven/ui/switch";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@aven/ui/tabs";
import { toast } from "@aven/ui/toast";
import { cn } from "cn";
import { useEffect, useId, useMemo, useState } from "react";

import { Markdown } from "@/components/markdown";

import { useGenerativeUiHost } from "../hooks/use-generative-ui-host";
import { HtmlPreviewFrame } from "./html-preview-frame";

const BAR_TONE = {
  neutral: "bg-primary",
  info: "bg-info",
  success: "bg-success",
  warning: "bg-meter",
  danger: "bg-destructive",
} as const;

function asScalar(value: unknown): FormulaVarValue {
  if (
    typeof value === "number" ||
    typeof value === "string" ||
    typeof value === "boolean" ||
    value === null ||
    value === undefined
  ) {
    return value;
  }

  return undefined;
}

export function HtmlPreviewView({ input }: { input: HtmlPreviewInput }) {
  return (
    <HtmlPreviewFrame
      html={input.html}
      title={input.title}
      caption={input.caption}
      initialHeight={input.height}
    />
  );
}

export function DiagramView({ input }: { input: DiagramInput }) {
  const renderId = useId().replace(/[^A-Za-z0-9_-]/g, "");
  const [svg, setSvg] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [showSource, setShowSource] = useState(false);
  const [zoom, setZoom] = useState(1);

  useEffect(() => {
    let cancelled = false;
    setError(null);

    const render = async () => {
      try {
        const mod = await import("mermaid");
        const mermaid = mod.default;
        const dark = document.documentElement.classList.contains("dark");
        mermaid.initialize({
          startOnLoad: false,
          securityLevel: "strict",
          theme: dark ? "dark" : "neutral",
          fontFamily: "inherit",
        });
        const result = await mermaid.render(`aven-mmd-${renderId}`, input.code);

        if (!cancelled) setSvg(result.svg);
      } catch (err) {
        if (!cancelled) {
          setSvg(null);
          setError(err instanceof Error ? err.message : "Could not render Mermaid diagram.");
        }
      }
    };

    void render();
    return () => {
      cancelled = true;
    };
  }, [input.code, renderId]);

  let body: React.ReactNode;

  if (showSource) {
    body = (
      <pre className="overflow-x-auto rounded-md border bg-muted/40 p-3 font-mono text-xs text-foreground">
        <code>{input.code}</code>
      </pre>
    );
  } else if (error) {
    body = (
      <div className="flex flex-col gap-2 rounded-md border border-dashed p-3 text-xs text-muted-foreground">
        <span>Diagram syntax error: {error}</span>
        <pre className="overflow-x-auto font-mono text-[11px] text-foreground">{input.code}</pre>
      </div>
    );
  } else if (svg) {
    body = (
      <div className="overflow-auto rounded-md bg-background/50 p-3">
        <div
          className="inline-block min-w-full origin-top-left transition-transform [&_svg]:mx-auto [&_svg]:max-w-full"
          style={{ transform: `scale(${zoom})` }}
          dangerouslySetInnerHTML={{ __html: svg }}
        />
      </div>
    );
  } else {
    body = (
      <div className="flex h-24 items-center justify-center">
        <Spinner />
      </div>
    );
  }

  return (
    <figure
      className="flex min-w-0 flex-col gap-2.5 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="diagram"
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        {input.title ? (
          <figcaption className="text-sm font-semibold text-foreground">{input.title}</figcaption>
        ) : (
          <span className="text-xs font-medium text-muted-foreground">Diagram</span>
        )}
        <div className="flex items-center gap-1">
          {!showSource && svg && (
            <>
              <Button
                type="button"
                size="icon-xs"
                variant="ghost"
                aria-label="Zoom out"
                onClick={() => setZoom((z) => Math.max(0.5, Number((z - 0.15).toFixed(2))))}
              >
                <IconZoomOut className="size-3.5" />
              </Button>
              <Button
                type="button"
                size="icon-xs"
                variant="ghost"
                aria-label="Reset zoom"
                onClick={() => setZoom(1)}
              >
                <IconRefresh className="size-3.5" />
              </Button>
              <Button
                type="button"
                size="icon-xs"
                variant="ghost"
                aria-label="Zoom in"
                onClick={() => setZoom((z) => Math.min(2.2, Number((z + 0.15).toFixed(2))))}
              >
                <IconZoomIn className="size-3.5" />
              </Button>
            </>
          )}
          <Button
            type="button"
            size="xs"
            variant="ghost"
            onClick={() => setShowSource((prev) => !prev)}
          >
            <IconCode className="size-3.5" />
            {showSource ? "Diagram" : "Source"}
          </Button>
          <Button
            type="button"
            size="xs"
            variant="ghost"
            onClick={() => {
              void copyToClipboard(input.code).then(() => {
                toast.add({ title: "Copied diagram source", type: "success" });
              });
            }}
          >
            <IconCopy className="size-3.5" />
          </Button>
        </div>
      </div>

      {body}

      {input.caption && <p className="text-xs text-muted-foreground">{input.caption}</p>}
    </figure>
  );
}

export function ComputedMetricView({ input }: { input: ComputedMetricInput }) {
  const vars = useMemo(() => {
    const record: Record<string, FormulaVarValue> = {};
    for (const [key, val] of Object.entries(input.vars)) record[key] = asScalar(val);
    return record;
  }, [input.vars]);

  const computed = useMemo(() => evaluateFormula(input.formula, vars), [input.formula, vars]);
  const formatted = useMemo(
    () =>
      formatFormulaValue(computed, {
        format: input.format,
        decimals: input.decimals,
        currency: input.currency,
        prefix: input.prefix,
        suffix: input.suffix,
      }),
    [computed, input.currency, input.decimals, input.format, input.prefix, input.suffix],
  );
  const label = typeof input.label === "string" ? input.label : String(input.label ?? "");
  let caption: string | undefined;

  if (input.caption !== undefined) {
    caption = typeof input.caption === "string" ? input.caption : String(input.caption);
  }

  const trend = input.trend ?? "neutral";
  let trendColor = "text-muted-foreground";

  if (trend === "up") trendColor = "text-success";
  else if (trend === "down") trendColor = "text-destructive";

  return (
    <div
      data-ui-component="computed-metric"
      className="flex min-w-0 flex-col gap-1 rounded-lg border bg-background/60 px-3 py-2.5"
    >
      <span className="text-[11px] font-medium tracking-wide text-muted-foreground uppercase">
        {label}
      </span>
      <strong className="text-xl font-semibold tracking-tight text-foreground tabular-nums">
        {formatted}
      </strong>
      {caption && (
        <span className={cn("inline-flex items-center gap-1 text-xs font-medium", trendColor)}>
          {trend === "up" && <IconArrowUpRight className="size-3.5" aria-hidden />}
          {trend === "down" && <IconArrowDownRight className="size-3.5" aria-hidden />}
          {trend === "neutral" && <IconMinus className="size-3" aria-hidden />}
          <span>{caption}</span>
        </span>
      )}
    </div>
  );
}

function initialCalcValues(controls: InteractiveCalcInput["controls"]) {
  const values: Record<string, number | boolean> = {};
  for (const control of controls) {
    values[control.name] =
      control.kind === "toggle" ? Boolean(control.defaultChecked) : control.defaultValue;
  }
  return values;
}

export function InteractiveCalcView({ input }: { input: InteractiveCalcInput }) {
  const host = useGenerativeUiHost();
  const [values, setValues] = useState<Record<string, number | boolean>>(() =>
    initialCalcValues(input.controls),
  );

  const reset = () => setValues(initialCalcValues(input.controls));

  const results = useMemo(
    () =>
      input.outputs.map((out) => {
        const numeric = evaluateFormula(out.formula, values);
        const maxVal = out.barMaxFormula ? evaluateFormula(out.barMaxFormula, values) : undefined;
        const formatted = formatFormulaValue(numeric, {
          format: out.format,
          decimals: out.decimals,
          currency: out.currency,
          prefix: out.prefix,
          suffix: out.suffix,
        });
        const pct =
          numeric !== undefined && maxVal !== undefined && maxVal > 0
            ? Math.min(100, Math.max(0, (numeric / maxVal) * 100))
            : undefined;
        return { out, numeric, formatted, pct };
      }),
    [input.outputs, values],
  );

  const handleApply = () => {
    if (!input.applyAction || !host.onSendMessage) return;

    const prompt = interpolatePromptTemplate(input.applyAction.promptTemplate, values);
    void host.onSendMessage(prompt);
  };

  return (
    <div
      className="flex min-w-0 flex-col gap-4 rounded-lg border bg-card/70 p-4"
      data-ui-component="interactive-calc"
    >
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <h3 className="text-sm font-semibold text-foreground">{input.title}</h3>
          {input.subtitle && <p className="text-xs text-muted-foreground">{input.subtitle}</p>}
        </div>
        <div className="flex flex-wrap items-center gap-1.5">
          {input.presets?.map((preset) => (
            <Button
              key={preset.label}
              type="button"
              size="xs"
              variant="outline"
              onClick={() => setValues((prev) => ({ ...prev, ...preset.values }))}
            >
              {preset.label}
            </Button>
          ))}
          <Button type="button" size="xs" variant="ghost" onClick={reset}>
            <IconRefresh className="size-3.5" />
            Reset
          </Button>
        </div>
      </div>

      <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
        <div className="flex min-w-0 flex-col gap-3.5">
          {input.controls.map((control) => {
            const current = values[control.name];

            if (control.kind === "slider") {
              const num = typeof current === "number" ? current : control.defaultValue;
              return (
                <div key={control.name} className="flex flex-col gap-1.5">
                  <div className="flex items-baseline justify-between gap-2 text-xs">
                    <Label className="font-medium text-foreground">{control.label}</Label>
                    <span className="font-mono font-medium text-foreground tabular-nums">
                      {control.prefix ?? ""}
                      {num}
                      {control.suffix ?? ""}
                    </span>
                  </div>
                  <Slider
                    min={control.min}
                    max={control.max}
                    step={control.step ?? 1}
                    value={[num]}
                    onValueChange={(next) => {
                      const val = Array.isArray(next) ? next[0] : next;

                      if (typeof val === "number") {
                        setValues((prev) => ({ ...prev, [control.name]: val }));
                      }
                    }}
                  />
                </div>
              );
            }

            if (control.kind === "toggle") {
              const checked = Boolean(current);
              return (
                <div
                  key={control.name}
                  className="flex items-center justify-between gap-3 rounded-md border bg-background/50 px-3 py-2"
                >
                  <div className="min-w-0">
                    <Label className="text-xs font-medium text-foreground">{control.label}</Label>
                    {control.description && (
                      <p className="text-[11px] text-muted-foreground">{control.description}</p>
                    )}
                  </div>
                  <Switch
                    checked={checked}
                    onCheckedChange={(next) =>
                      setValues((prev) => ({ ...prev, [control.name]: Boolean(next) }))
                    }
                  />
                </div>
              );
            }

            if (control.kind === "select") {
              const num = typeof current === "number" ? current : control.defaultValue;
              const selectedOption = control.options.find((opt) => opt.value === num);
              return (
                <div key={control.name} className="flex flex-col gap-1.5">
                  <Label className="text-xs font-medium text-foreground">{control.label}</Label>
                  <Select
                    value={String(num)}
                    onValueChange={(next) => {
                      const parsed = Number(next);

                      if (Number.isFinite(parsed)) {
                        setValues((prev) => ({ ...prev, [control.name]: parsed }));
                      }
                    }}
                  >
                    <SelectTrigger className="w-full">
                      <SelectValue>{selectedOption?.label ?? String(num)}</SelectValue>
                    </SelectTrigger>
                    <SelectContent>
                      {control.options.map((opt) => (
                        <SelectItem key={`${opt.label}-${opt.value}`} value={String(opt.value)}>
                          {opt.label}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
              );
            }

            const num = typeof current === "number" ? current : control.defaultValue;
            return (
              <div key={control.name} className="flex flex-col gap-1.5">
                <Label className="text-xs font-medium text-foreground">{control.label}</Label>
                <div className="flex items-center gap-1.5">
                  {control.prefix && (
                    <span className="text-xs text-muted-foreground">{control.prefix}</span>
                  )}
                  <Input
                    type="number"
                    min={control.min}
                    max={control.max}
                    step={control.step ?? 1}
                    value={String(num)}
                    onChange={(event) => {
                      const parsed = Number(event.target.value);

                      if (Number.isFinite(parsed)) {
                        setValues((prev) => ({ ...prev, [control.name]: parsed }));
                      }
                    }}
                  />
                  {control.suffix && (
                    <span className="text-xs text-muted-foreground">{control.suffix}</span>
                  )}
                </div>
              </div>
            );
          })}
        </div>

        <div className="flex min-w-0 flex-col gap-2.5">
          {results.map(({ out, formatted, pct }) => (
            <div
              key={out.label}
              className={cn(
                "flex flex-col gap-1.5 rounded-lg border px-3.5 py-2.5",
                out.highlight ? "border-primary/40 bg-primary/5" : "bg-background/60",
              )}
            >
              <span className="text-[11px] font-medium tracking-wide text-muted-foreground uppercase">
                {out.label}
              </span>
              <strong
                className={cn(
                  "font-semibold tracking-tight text-foreground tabular-nums",
                  out.highlight ? "text-2xl" : "text-lg",
                )}
              >
                {formatted}
              </strong>
              {pct !== undefined && (
                <div className="h-1.5 w-full overflow-hidden rounded-full bg-muted">
                  <div
                    className={cn(
                      "h-full rounded-full transition-all",
                      BAR_TONE[out.tone ?? "info"],
                    )}
                    style={{ width: `${pct}%` }}
                  />
                </div>
              )}
            </div>
          ))}
        </div>
      </div>

      {input.applyAction && (
        <div className="flex justify-end border-t pt-3">
          <Button
            type="button"
            size="sm"
            disabled={!host.canInteract || !host.onSendMessage}
            onClick={handleApply}
          >
            {input.applyAction.label}
          </Button>
        </div>
      )}
    </div>
  );
}

function VariantCard({ variant }: { variant: VariantSwitcherInput["variants"][number] }) {
  const host = useGenerativeUiHost();

  return (
    <div className="flex min-w-0 flex-col gap-3 rounded-lg border bg-background/60 p-3.5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <h4 className="text-sm font-semibold text-foreground">{variant.label}</h4>
          {variant.badge && (
            <Badge variant="outline" className="text-[10px]">
              {variant.badge}
            </Badge>
          )}
        </div>
        {variant.applyPrompt && (
          <Button
            type="button"
            size="xs"
            disabled={!host.canInteract || !host.onSendMessage}
            onClick={() => host.onSendMessage?.(variant.applyPrompt!)}
          >
            {variant.applyLabel ?? `Apply ${variant.label}`}
          </Button>
        )}
      </div>

      {variant.summary && (
        <div className="text-xs text-muted-foreground [&_.prose]:text-xs [&_.prose]:leading-relaxed [&_.prose]:text-muted-foreground [&_.prose_p]:my-0">
          <Markdown>{variant.summary}</Markdown>
        </div>
      )}

      {variant.previewHtml && (
        <HtmlPreviewFrame
          html={variant.previewHtml}
          title={variant.label}
          initialHeight={variant.previewHeight}
          embedded
        />
      )}

      {variant.previewMarkdown && (
        <div className="rounded-md border bg-card/60 p-3 text-xs">
          <Markdown>{variant.previewMarkdown}</Markdown>
        </div>
      )}

      {variant.code && (
        <pre className="overflow-x-auto rounded-md border bg-muted/40 p-2.5 font-mono text-xs text-foreground">
          <code>{variant.code}</code>
        </pre>
      )}

      {((variant.pros?.length ?? 0) > 0 || (variant.cons?.length ?? 0) > 0) && (
        <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
          {variant.pros && variant.pros.length > 0 && (
            <ul className="flex flex-col gap-1 text-xs">
              {variant.pros.map((item, idx) => (
                <li key={idx} className="flex items-start gap-1.5 text-foreground/90">
                  <IconPlus className="mt-0.5 size-3.5 shrink-0 text-success" />
                  <span>{item}</span>
                </li>
              ))}
            </ul>
          )}
          {variant.cons && variant.cons.length > 0 && (
            <ul className="flex flex-col gap-1 text-xs">
              {variant.cons.map((item, idx) => (
                <li key={idx} className="flex items-start gap-1.5 text-muted-foreground">
                  <IconX className="mt-0.5 size-3.5 shrink-0 text-destructive" />
                  <span>{item}</span>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
}

export function VariantSwitcherView({ input }: { input: VariantSwitcherInput }) {
  const layout = input.layout ?? "tabs";
  const initialId =
    input.variants.find((variant) => variant.id === input.defaultVariantId)?.id ??
    input.variants[0]?.id ??
    "";

  return (
    <div
      className="flex min-w-0 flex-col gap-3 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="variant-switcher"
    >
      <div>
        <h3 className="text-sm font-semibold text-foreground">{input.title}</h3>
        {input.subtitle && <p className="text-xs text-muted-foreground">{input.subtitle}</p>}
      </div>

      {layout === "side_by_side" ? (
        <div
          className={cn(
            "grid gap-3",
            input.variants.length === 2
              ? "grid-cols-1 md:grid-cols-2"
              : "grid-cols-1 lg:grid-cols-3",
          )}
        >
          {input.variants.map((variant) => (
            <VariantCard key={variant.id} variant={variant} />
          ))}
        </div>
      ) : (
        <Tabs defaultValue={initialId} className="min-w-0 flex-col gap-3">
          <TabsList className="h-9 max-w-full overflow-x-auto">
            {input.variants.map((variant) => (
              <TabsTrigger key={variant.id} value={variant.id} className="gap-1.5 px-3">
                <span>{variant.label}</span>
                {variant.badge && (
                  <span className="rounded bg-primary/10 px-1 text-[10px] text-primary">
                    {variant.badge}
                  </span>
                )}
              </TabsTrigger>
            ))}
          </TabsList>
          {input.variants.map((variant) => (
            <TabsContent key={variant.id} value={variant.id} className="min-w-0">
              <VariantCard variant={variant} />
            </TabsContent>
          ))}
        </Tabs>
      )}
    </div>
  );
}

export function SubmittedFormSummary({ output }: { output: string }) {
  let entries: [string, unknown][] = [];
  let declined = false;

  try {
    const parsed: unknown = JSON.parse(output);

    if (typeof parsed === "object" && parsed !== null && !Array.isArray(parsed)) {
      const record = parsed as Record<string, unknown>;

      if (record.declined === true) declined = true;
      else entries = Object.entries(record);
    }
  } catch {
    return null;
  }

  if (declined) {
    return (
      <div className="flex items-center gap-1.5 border-t pt-2.5 text-xs text-muted-foreground">
        <IconX className="size-3.5" />
        <span>Form declined</span>
      </div>
    );
  }

  if (entries.length === 0) return null;

  return (
    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 border-t pt-2.5 text-xs text-muted-foreground">
      <span className="inline-flex items-center gap-1 font-medium text-success">
        <IconCheck className="size-3.5" />
        Submitted
      </span>
      {entries.map(([key, val]) => (
        <span key={key} className="truncate">
          <span className="font-medium text-foreground">{key}:</span>{" "}
          {typeof val === "object" ? JSON.stringify(val) : String(val)}
        </span>
      ))}
    </div>
  );
}
