import type {
  CodeBlockInput,
  DiffViewInput,
  MarkdownBlockInput,
} from "@aven/generative-ui/components";
import { IconCopy, IconExternalLink } from "@tabler/icons-react";
import { Button } from "@aven/ui/button";
import { copyToClipboard } from "@aven/ui/clipboard";
import { toast } from "@aven/ui/toast";
import { cn } from "cn";
import { useMemo } from "react";

import { Markdown } from "@/components/markdown";

import { useGenerativeUiHost } from "../hooks/use-generative-ui-host";

function asText(value: unknown): string {
  if (typeof value === "string") return value;

  if (value === null || value === undefined) return "";

  return String(value);
}

export function MarkdownBlockView({ input }: { input: MarkdownBlockInput }) {
  return (
    <div className={cn("min-w-0", input.compact && "text-xs")} data-ui-component="markdown-block">
      <Markdown>{asText(input.content)}</Markdown>
    </div>
  );
}

export function CodeBlockView({ input }: { input: CodeBlockInput }) {
  const host = useGenerativeUiHost();
  const code = asText(input.code);
  const label = input.filename ?? input.language ?? "code";

  return (
    <div
      className="flex min-w-0 flex-col overflow-hidden rounded-lg border bg-card/80"
      data-ui-component="code-block"
    >
      <div className="flex items-center justify-between gap-2 border-b bg-muted/40 px-3 py-1.5">
        <span className="truncate font-mono text-xs text-muted-foreground">{label}</span>
        <div className="flex items-center gap-1">
          {input.openFilePath && host.onOpenFile && (
            <Button
              type="button"
              size="xs"
              variant="ghost"
              onClick={() => host.onOpenFile?.(input.openFilePath!)}
            >
              <IconExternalLink className="size-3.5" />
              Open
            </Button>
          )}
          <Button
            type="button"
            size="xs"
            variant="ghost"
            onClick={() => {
              void copyToClipboard(code).then(() => {
                toast.add({ title: "Copied code", type: "success" });
              });
            }}
          >
            <IconCopy className="size-3.5" />
            Copy
          </Button>
        </div>
      </div>
      <pre className="overflow-x-auto p-3 font-mono text-xs leading-relaxed text-foreground">
        <code>{code}</code>
      </pre>
    </div>
  );
}

type DiffRow = { kind: "ctx" | "del" | "add"; text: string };

function buildSimpleDiff(oldText: string, newText: string): DiffRow[] {
  const oldLines = oldText.split("\n");
  const newLines = newText.split("\n");
  const rows: DiffRow[] = [];
  let i = 0;
  let j = 0;

  while (i < oldLines.length || j < newLines.length) {
    const a = oldLines[i];
    const b = newLines[j];

    if (a === b && a !== undefined) {
      rows.push({ kind: "ctx", text: a });
      i += 1;
      j += 1;
      continue;
    }

    if (a !== undefined && b !== undefined) {
      const nextAInB = newLines.indexOf(a, j + 1);
      const nextBInA = oldLines.indexOf(b, i + 1);

      if (nextAInB !== -1 && (nextBInA === -1 || nextAInB - j <= nextBInA - i)) {
        rows.push({ kind: "add", text: b });
        j += 1;
        continue;
      }

      if (nextBInA !== -1) {
        rows.push({ kind: "del", text: a });
        i += 1;
        continue;
      }

      rows.push({ kind: "del", text: a });
      rows.push({ kind: "add", text: b });
      i += 1;
      j += 1;
      continue;
    }

    if (a !== undefined) {
      rows.push({ kind: "del", text: a });
      i += 1;
    } else if (b !== undefined) {
      rows.push({ kind: "add", text: b });
      j += 1;
    }
  }

  return rows;
}

export function DiffView({ input }: { input: DiffViewInput }) {
  const host = useGenerativeUiHost();
  const rows = useMemo(
    () => buildSimpleDiff(input.oldCode, input.newCode),
    [input.oldCode, input.newCode],
  );
  const added = rows.filter((row) => row.kind === "add").length;
  const removed = rows.filter((row) => row.kind === "del").length;

  return (
    <div
      className="flex min-w-0 flex-col overflow-hidden rounded-lg border bg-card/80"
      data-ui-component="diff-view"
    >
      <div className="flex flex-wrap items-center justify-between gap-2 border-b bg-muted/40 px-3 py-1.5">
        <div className="flex min-w-0 items-center gap-2">
          <span className="truncate font-mono text-xs text-foreground">
            {input.filename ?? "Diff"}
          </span>
          <span className="font-mono text-[11px] text-success tabular-nums">+{added}</span>
          <span className="font-mono text-[11px] text-destructive tabular-nums">-{removed}</span>
        </div>
        <div className="flex items-center gap-1">
          {input.openFilePath && host.onOpenFile && (
            <Button
              type="button"
              size="xs"
              variant="ghost"
              onClick={() => host.onOpenFile?.(input.openFilePath!)}
            >
              <IconExternalLink className="size-3.5" />
              Open
            </Button>
          )}
          <Button
            type="button"
            size="xs"
            variant="ghost"
            onClick={() => {
              void copyToClipboard(input.newCode).then(() => {
                toast.add({ title: "Copied updated code", type: "success" });
              });
            }}
          >
            <IconCopy className="size-3.5" />
            Copy new
          </Button>
        </div>
      </div>
      <pre className="overflow-x-auto py-2 font-mono text-xs leading-5">
        {rows.map((row, index) => {
          let prefix = " ";

          if (row.kind === "add") prefix = "+";
          else if (row.kind === "del") prefix = "-";

          return (
            <div
              key={index}
              className={cn(
                "px-3 whitespace-pre",
                row.kind === "add" && "bg-success/10 text-success",
                row.kind === "del" && "bg-destructive/10 text-destructive",
                row.kind === "ctx" && "text-muted-foreground",
              )}
            >
              <span className="mr-2 inline-block w-3 select-none">{prefix}</span>
              <span>{row.text}</span>
            </div>
          );
        })}
      </pre>
    </div>
  );
}
