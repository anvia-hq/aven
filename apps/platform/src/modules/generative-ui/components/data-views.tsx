import type { ShowTableInput } from "@anvia/core/ui";
import type {
  AccordionInput,
  CalloutInput,
  ComparisonMatrixInput,
  KvListInput,
  MeterGroupInput,
  TimelineInput,
} from "@aven/generative-ui/components";
import {
  IconAlertCircle,
  IconAlertTriangle,
  IconArrowsSort,
  IconCheck,
  IconChevronRight,
  IconCircleCheck,
  IconCircleDashed,
  IconCircleDot,
  IconCopy,
  IconInfoCircle,
  IconMinus,
  IconSearch,
  IconSortAscending,
  IconSortDescending,
  IconX,
} from "@tabler/icons-react";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { copyToClipboard } from "@aven/ui/clipboard";
import { Collapsible, CollapsibleContent, CollapsibleTrigger } from "@aven/ui/collapsible";
import { Input } from "@aven/ui/input";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@aven/ui/table";
import { toast } from "@aven/ui/toast";
import { cn } from "cn";
import { useMemo, useState } from "react";

import { Markdown } from "@/components/markdown";

import { useGenerativeUiHost } from "../hooks/use-generative-ui-host";

const TONE_SURFACE = {
  neutral: "border-border bg-muted/40 text-foreground",
  info: "border-info/30 bg-info/10 text-foreground",
  success: "border-success/30 bg-success/10 text-foreground",
  warning: "border-meter/30 bg-meter/10 text-foreground",
  danger: "border-destructive/30 bg-destructive/10 text-foreground",
} as const;

const TONE_TEXT = {
  neutral: "text-foreground",
  info: "text-info",
  success: "text-success",
  warning: "text-meter",
  danger: "text-destructive",
} as const;

const TONE_BAR = {
  neutral: "bg-primary",
  info: "bg-info",
  success: "bg-success",
  warning: "bg-meter",
  danger: "bg-destructive",
} as const;

function displayScalar(value: unknown): string {
  if (value === null || value === undefined) return "—";

  if (typeof value === "boolean") return value ? "Yes" : "No";

  if (typeof value === "number" || typeof value === "string") return String(value);

  return JSON.stringify(value);
}

export function ShowTableView({ input }: { input: ShowTableInput }) {
  const [query, setQuery] = useState("");
  const [sort, setSort] = useState<{ key: string; dir: "asc" | "desc" } | null>(null);

  const numericColumns = useMemo(() => {
    const set = new Set<string>();
    for (const column of input.columns) {
      const hasValue = input.rows.some(
        (row) => row[column.key] !== null && row[column.key] !== undefined,
      );
      const allNumeric = input.rows.every((row) => {
        const val = row[column.key];
        return val === null || val === undefined || typeof val === "number";
      });

      if (hasValue && allNumeric) set.add(column.key);
    }
    return set;
  }, [input.columns, input.rows]);

  const filtered = useMemo(() => {
    const needle = query.trim().toLowerCase();
    const base = needle
      ? input.rows.filter((row) =>
          input.columns.some((col) => displayScalar(row[col.key]).toLowerCase().includes(needle)),
        )
      : input.rows;

    if (!sort) return base;

    return [...base].sort((left, right) => {
      const a = left[sort.key];
      const b = right[sort.key];
      const factor = sort.dir === "asc" ? 1 : -1;

      if (typeof a === "number" && typeof b === "number") return (a - b) * factor;

      return (
        displayScalar(a).localeCompare(displayScalar(b), undefined, { numeric: true }) * factor
      );
    });
  }, [input.columns, input.rows, query, sort]);

  const toggleSort = (key: string) => {
    setSort((prev) => {
      if (prev?.key !== key) return { key, dir: "asc" };

      return prev.dir === "asc" ? { key, dir: "desc" } : null;
    });
  };

  const copyCsv = () => {
    const escapeCell = (val: unknown) => {
      const text = val === null || val === undefined ? "" : String(val);
      return /[",\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
    };
    const header = input.columns.map((col) => escapeCell(col.label)).join(",");
    const lines = filtered.map((row) =>
      input.columns.map((col) => escapeCell(row[col.key])).join(","),
    );
    void copyToClipboard([header, ...lines].join("\n")).then((copied) => {
      if (copied) toast.add({ title: "Copied table as CSV", type: "success" });
    });
  };

  return (
    <div
      className="flex min-w-0 flex-col gap-2.5 rounded-lg border bg-card/70 p-3"
      data-ui-component="table"
    >
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex min-w-0 items-center gap-2">
          {input.title && (
            <h3 className="truncate text-sm font-semibold text-foreground">{input.title}</h3>
          )}
          <span className="text-xs text-muted-foreground tabular-nums">
            {filtered.length === input.rows.length
              ? `${input.rows.length} rows`
              : `${filtered.length} of ${input.rows.length}`}
          </span>
        </div>
        <div className="flex items-center gap-1.5">
          {input.rows.length > 6 && (
            <div className="relative">
              <IconSearch
                aria-hidden
                className="pointer-events-none absolute top-1/2 left-2 size-3.5 -translate-y-1/2 text-muted-foreground"
              />
              <Input
                value={query}
                onChange={(event) => setQuery(event.target.value)}
                placeholder="Filter..."
                aria-label="Filter table rows"
                className="h-7 w-40 pl-7 text-xs"
              />
            </div>
          )}
          <Button type="button" variant="ghost" size="xs" onClick={copyCsv}>
            <IconCopy className="size-3.5" />
            CSV
          </Button>
        </div>
      </div>
      <div className="overflow-x-auto rounded-md border">
        <Table>
          <TableHeader>
            <TableRow>
              {input.columns.map((column) => {
                const numeric = numericColumns.has(column.key);
                const sorted = sort?.key === column.key ? sort.dir : null;
                return (
                  <TableHead key={column.key} className={cn(numeric && "text-right")}>
                    <Button
                      type="button"
                      variant="ghost"
                      size="xs"
                      onClick={() => toggleSort(column.key)}
                      className={cn("-mx-1.5 h-6 gap-1 px-1.5 font-medium", numeric && "ml-auto")}
                    >
                      <span>{column.label}</span>
                      {sorted === "asc" && <IconSortAscending className="size-3.5" />}
                      {sorted === "desc" && <IconSortDescending className="size-3.5" />}
                      {sorted === null && <IconArrowsSort className="size-3 opacity-40" />}
                    </Button>
                  </TableHead>
                );
              })}
            </TableRow>
          </TableHeader>
          <TableBody>
            {filtered.length === 0 ? (
              <TableRow>
                <TableCell
                  colSpan={Math.max(input.columns.length, 1)}
                  className="text-center text-xs text-muted-foreground"
                >
                  No matching rows
                </TableCell>
              </TableRow>
            ) : (
              filtered.map((row, rowIndex) => (
                <TableRow key={rowIndex}>
                  {input.columns.map((column) => {
                    const numeric = numericColumns.has(column.key);
                    return (
                      <TableCell
                        key={column.key}
                        className={cn("text-xs", numeric && "text-right tabular-nums")}
                      >
                        {displayScalar(row[column.key])}
                      </TableCell>
                    );
                  })}
                </TableRow>
              ))
            )}
          </TableBody>
        </Table>
      </div>
    </div>
  );
}

export function ComparisonMatrixView({ input }: { input: ComparisonMatrixInput }) {
  const host = useGenerativeUiHost();

  const renderCell = (value: ComparisonMatrixInput["rows"][number]["values"][string]) => {
    if (value === true) {
      return <IconCheck className="mx-auto size-4 text-success" aria-label="Yes" />;
    }

    if (value === false) {
      return <IconX className="mx-auto size-4 text-muted-foreground/60" aria-label="No" />;
    }

    if (value === null || value === undefined) {
      return <IconMinus className="mx-auto size-3.5 text-muted-foreground/50" aria-label="None" />;
    }

    if (typeof value === "object") {
      return (
        <span
          className={cn(
            "inline-flex items-center gap-1 text-xs",
            value.tone ? TONE_TEXT[value.tone] : "text-foreground",
          )}
        >
          {value.status === "yes" && <IconCheck className="size-3.5 shrink-0 text-success" />}
          {value.status === "no" && <IconX className="size-3.5 shrink-0 text-destructive" />}
          {value.status === "partial" && <IconMinus className="size-3.5 shrink-0 text-meter" />}
          <span>{value.text}</span>
        </span>
      );
    }

    return <span className="text-xs text-foreground">{String(value)}</span>;
  };

  return (
    <div
      className="flex min-w-0 flex-col gap-3 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="comparison-matrix"
    >
      {(input.title || input.subtitle) && (
        <div>
          {input.title && <h3 className="text-sm font-semibold text-foreground">{input.title}</h3>}
          {input.subtitle && <p className="text-xs text-muted-foreground">{input.subtitle}</p>}
        </div>
      )}
      <div className="overflow-x-auto rounded-md border">
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead className="min-w-36 text-xs">Feature</TableHead>
              {input.columns.map((column) => (
                <TableHead
                  key={column.id}
                  className={cn(
                    "min-w-32 text-center align-top",
                    column.highlight && "bg-primary/5",
                  )}
                >
                  <div className="flex flex-col items-center gap-1 py-1">
                    <div className="flex items-center gap-1.5">
                      <span className="text-xs font-semibold text-foreground">{column.label}</span>
                      {column.badge && (
                        <Badge variant="outline" className="text-[10px]">
                          {column.badge}
                        </Badge>
                      )}
                    </div>
                    {column.subtitle && (
                      <span className="text-[11px] font-normal text-muted-foreground">
                        {column.subtitle}
                      </span>
                    )}
                  </div>
                </TableHead>
              ))}
            </TableRow>
          </TableHeader>
          <TableBody>
            {input.rows.map((row, idx) => (
              <TableRow key={`${row.feature}-${idx}`}>
                <TableCell className="text-xs font-medium text-foreground">
                  <div className="flex flex-col">
                    <span>{row.feature}</span>
                    {row.category && (
                      <span className="text-[10px] font-normal text-muted-foreground">
                        {row.category}
                      </span>
                    )}
                  </div>
                </TableCell>
                {input.columns.map((column) => (
                  <TableCell
                    key={column.id}
                    className={cn("text-center", column.highlight && "bg-primary/5")}
                  >
                    {renderCell(row.values[column.id] ?? null)}
                  </TableCell>
                ))}
              </TableRow>
            ))}
            {input.columns.some((col) => col.actionPrompt) && (
              <TableRow>
                <TableCell />
                {input.columns.map((column) => (
                  <TableCell
                    key={column.id}
                    className={cn("text-center", column.highlight && "bg-primary/5")}
                  >
                    {column.actionPrompt && (
                      <Button
                        type="button"
                        size="xs"
                        variant={column.highlight ? "default" : "outline"}
                        disabled={!host.canInteract || !host.onSendMessage}
                        onClick={() => host.onSendMessage?.(column.actionPrompt!)}
                      >
                        {column.actionLabel ?? `Choose ${column.label}`}
                      </Button>
                    )}
                  </TableCell>
                ))}
              </TableRow>
            )}
          </TableBody>
        </Table>
      </div>
    </div>
  );
}

export function MeterGroupView({ input }: { input: MeterGroupInput }) {
  const variant = input.variant ?? "bars";
  const stickCount = 20;

  return (
    <div
      className="flex min-w-0 flex-col gap-3 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="meter-group"
    >
      {input.title && <h3 className="text-sm font-semibold text-foreground">{input.title}</h3>}
      <div className="flex flex-col gap-3">
        {input.items.map((item, idx) => {
          const numeric = Number(item.value);
          const max = item.max ?? 100;
          const ratio = Number.isFinite(numeric) ? Math.min(1, Math.max(0, numeric / max)) : 0;
          const pct = Math.round(ratio * 100);
          let fallbackTone: keyof typeof TONE_BAR = "info";

          if (pct >= 85) fallbackTone = "danger";
          else if (pct >= 65) fallbackTone = "warning";

          const tone = item.tone ?? fallbackTone;
          const filledSticks = Math.round(ratio * stickCount);

          return (
            <div key={`${item.label}-${idx}`} className="flex flex-col gap-1.5">
              <div className="flex items-baseline justify-between gap-2 text-xs">
                <span className="font-medium text-foreground">{item.label}</span>
                <div className="flex items-baseline gap-2 tabular-nums">
                  {item.detail && <span className="text-muted-foreground">{item.detail}</span>}
                  <span className="font-semibold text-foreground">{item.display ?? `${pct}%`}</span>
                </div>
              </div>
              {variant === "sticks" ? (
                <div
                  className="flex h-4 items-end gap-1"
                  role="img"
                  aria-label={`${item.label}: ${item.display ?? `${pct}%`}`}
                >
                  {Array.from({ length: stickCount }, (_, stick) => (
                    <span
                      key={stick}
                      className={cn(
                        "h-full flex-1 rounded-[2px]",
                        stick < filledSticks ? TONE_BAR[tone] : "bg-muted",
                      )}
                    />
                  ))}
                </div>
              ) : (
                <div className="h-2 w-full overflow-hidden rounded-full bg-muted">
                  <div
                    className={cn("h-full rounded-full transition-all", TONE_BAR[tone])}
                    style={{ width: `${pct}%` }}
                  />
                </div>
              )}
            </div>
          );
        })}
      </div>
    </div>
  );
}

export function TimelineView({ input }: { input: TimelineInput }) {
  return (
    <div
      className="flex min-w-0 flex-col gap-3 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="timeline"
    >
      {input.title && <h3 className="text-sm font-semibold text-foreground">{input.title}</h3>}
      <ol className="flex flex-col gap-3">
        {input.items.map((item, idx) => {
          const status = item.status ?? "pending";
          return (
            <li key={item.id ?? `${item.title}-${idx}`} className="relative flex gap-3">
              <div className="flex flex-col items-center">
                <span className="mt-0.5 shrink-0">
                  {status === "done" && <IconCircleCheck className="size-4 text-success" />}
                  {status === "active" && <IconCircleDot className="size-4 text-info" />}
                  {status === "error" && <IconAlertCircle className="size-4 text-destructive" />}
                  {status === "pending" && (
                    <IconCircleDashed className="size-4 text-muted-foreground" />
                  )}
                </span>
                {idx < input.items.length - 1 && <span className="mt-1 w-px flex-1 bg-border" />}
              </div>
              <div className="min-w-0 flex-1 pb-1">
                <div className="flex flex-wrap items-baseline justify-between gap-2">
                  <span className="text-sm font-medium text-foreground">{item.title}</span>
                  {item.timestamp && (
                    <span className="text-[11px] text-muted-foreground tabular-nums">
                      {item.timestamp}
                    </span>
                  )}
                </div>
                {item.subtitle && <p className="text-xs text-muted-foreground">{item.subtitle}</p>}
                {item.detail && (
                  <p className="mt-1 text-xs leading-relaxed text-foreground/85">{item.detail}</p>
                )}
              </div>
            </li>
          );
        })}
      </ol>
    </div>
  );
}

export function AccordionView({ input }: { input: AccordionInput }) {
  return (
    <div
      className="flex min-w-0 flex-col divide-y rounded-lg border bg-card/70"
      data-ui-component="accordion"
    >
      {input.items.map((item) => (
        <Collapsible key={item.id} defaultOpen={item.defaultOpen}>
          <CollapsibleTrigger className="group flex w-full items-center gap-2 px-3.5 py-2.5 text-left text-sm font-medium text-foreground hover:bg-muted/40">
            <IconChevronRight
              aria-hidden
              className="size-3.5 shrink-0 text-muted-foreground transition-transform group-data-[panel-open]:rotate-90"
            />
            <span className="min-w-0 flex-1 truncate">{item.title}</span>
            {item.subtitle && (
              <span className="truncate text-xs font-normal text-muted-foreground">
                {item.subtitle}
              </span>
            )}
            {item.badge && (
              <Badge variant="outline" className="text-[10px]">
                {item.badge}
              </Badge>
            )}
          </CollapsibleTrigger>
          <CollapsibleContent className="px-3.5 pb-3 [&_.prose]:text-xs [&_.prose]:leading-relaxed [&_.prose]:text-muted-foreground [&_.prose_p]:my-1">
            <Markdown>{item.content}</Markdown>
          </CollapsibleContent>
        </Collapsible>
      ))}
    </div>
  );
}

export function KvListView({ input }: { input: KvListInput }) {
  const columns = input.columns ?? 2;

  return (
    <div
      className="flex min-w-0 flex-col gap-2.5 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="kv-list"
    >
      {input.title && <h3 className="text-sm font-semibold text-foreground">{input.title}</h3>}
      <dl
        className={cn(
          "grid gap-x-4 gap-y-2.5",
          columns === 2 ? "grid-cols-1 sm:grid-cols-2" : "grid-cols-1",
        )}
      >
        {input.items.map((item, idx) => {
          const rendered = displayScalar(item.value);
          return (
            <div key={`${item.label}-${idx}`} className="flex min-w-0 flex-col gap-0.5">
              <dt className="text-[11px] font-medium text-muted-foreground">{item.label}</dt>
              <dd className="flex min-w-0 items-center gap-1.5">
                <span
                  className={cn(
                    "min-w-0 truncate text-xs",
                    item.mono && "font-mono",
                    item.tone ? TONE_TEXT[item.tone] : "text-foreground",
                  )}
                >
                  {rendered}
                </span>
                {item.copyable && (
                  <Button
                    type="button"
                    size="icon-xs"
                    variant="ghost"
                    aria-label={`Copy ${item.label}`}
                    onClick={() => {
                      void copyToClipboard(rendered).then((copied) => {
                        if (copied) toast.add({ title: `Copied ${item.label}`, type: "success" });
                      });
                    }}
                  >
                    <IconCopy className="size-3" />
                  </Button>
                )}
              </dd>
            </div>
          );
        })}
      </dl>
    </div>
  );
}

export function CalloutView({ input }: { input: CalloutInput }) {
  const tone = input.tone ?? "info";
  const body = displayScalar(input.body);

  return (
    <div
      role="note"
      data-ui-component="callout"
      className={cn("flex gap-2.5 rounded-lg border px-3.5 py-2.5 text-xs", TONE_SURFACE[tone])}
    >
      <span className="mt-0.5 shrink-0">
        {tone === "success" && <IconCircleCheck className="size-4 text-success" />}
        {tone === "warning" && <IconAlertTriangle className="size-4 text-meter" />}
        {tone === "danger" && <IconAlertCircle className="size-4 text-destructive" />}
        {(tone === "info" || tone === "neutral") && <IconInfoCircle className="size-4 text-info" />}
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        {input.title && <strong className="font-semibold text-foreground">{input.title}</strong>}
        <div className="[&_.prose]:text-xs [&_.prose]:leading-relaxed [&_.prose]:text-foreground/90 [&_.prose_p]:my-0.5">
          <Markdown>{body}</Markdown>
        </div>
      </div>
    </div>
  );
}
