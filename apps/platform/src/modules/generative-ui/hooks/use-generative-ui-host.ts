import type { JsonValue } from "@anvia/core";
import type { ComposedUIAction } from "@anvia/core/ui";
import type { ChatMessage } from "@aven/protocol/types";
import { copyToClipboard } from "@aven/ui/clipboard";
import { toast } from "@aven/ui/toast";
import { createContext, useContext } from "react";

import type { GenerativeUiHost } from "../types";

export const GenerativeUiHostContext = createContext<GenerativeUiHost>({
  canInteract: false,
});

export function useGenerativeUiHost() {
  return useContext(GenerativeUiHostContext);
}

function parseOutputValue(raw: string): JsonValue {
  try {
    return JSON.parse(raw) as JsonValue;
  } catch {
    return raw;
  }
}

export function toolOutputsFromMessages(
  messages: readonly ChatMessage[],
): ReadonlyMap<string, JsonValue> {
  const outputs = new Map<string, JsonValue>();

  for (const message of messages) {
    if (message.role !== "assistant") continue;

    for (const part of message.parts) {
      if (part.type !== "tool" || part.tool.status !== "done" || !part.tool.output) continue;

      outputs.set(part.tool.id, parseOutputValue(part.tool.output));
    }
  }

  return outputs;
}

function triggerDownload(filename: string, content: string, mimeType: string) {
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function toCsv(rows: readonly Record<string, unknown>[]): string {
  const keys = Array.from(new Set(rows.flatMap((row) => Object.keys(row))));
  const escapeCell = (value: unknown) => {
    const str = value === null || value === undefined ? "" : String(value);
    return /[",\n]/.test(str) ? `"${str.replaceAll('"', '""')}"` : str;
  };
  const header = keys.map(escapeCell).join(",");
  const body = rows.map((row) => keys.map((key) => escapeCell(row[key])).join(","));
  return [header, ...body].join("\n");
}

export function dispatchClientAction(
  host: GenerativeUiHost,
  action: Extract<ComposedUIAction, { type: "client_action" }>,
) {
  const payload = action.payload ?? {};

  if (action.name === "copy_text") {
    const text = typeof payload.text === "string" ? payload.text : JSON.stringify(payload, null, 2);
    void copyToClipboard(text).then(() => {
      toast.add({
        title:
          typeof payload.label === "string" ? `Copied ${payload.label}` : "Copied to clipboard",
        type: "success",
      });
    });
    return;
  }

  if (action.name === "open_file") {
    const path = typeof payload.path === "string" ? payload.path.trim() : "";

    if (path && host.onOpenFile) host.onOpenFile(path);

    return;
  }

  if (action.name === "open_changes") {
    host.onOpenChanges?.();
    return;
  }

  if (action.name === "open_port") {
    const port = typeof payload.port === "number" ? payload.port : Number(payload.port);
    const path = typeof payload.path === "string" ? payload.path : undefined;

    if (Number.isInteger(port) && port > 0 && port <= 65535 && host.onOpenPort) {
      host.onOpenPort(port, path);
    }

    return;
  }

  if (action.name === "export_data") {
    const format = payload.format === "csv" ? "csv" : "json";
    const filename =
      typeof payload.filename === "string" && payload.filename.trim()
        ? payload.filename.trim()
        : `export.${format}`;
    const data = payload.data ?? payload;

    if (format === "csv" && Array.isArray(data)) {
      const records = data.filter(
        (entry): entry is Record<string, unknown> =>
          typeof entry === "object" && entry !== null && !Array.isArray(entry),
      );
      triggerDownload(filename, toCsv(records), "text/csv;charset=utf-8");
      return;
    }

    triggerDownload(filename, JSON.stringify(data, null, 2), "application/json;charset=utf-8");
  }
}

export function formatSubmittedFormPrompt(values: Record<string, JsonValue>): string {
  const entries = Object.entries(values);

  if (entries.length === 0) return "Submitted form.";

  const lines = entries.map(([key, value]) => {
    const rendered =
      typeof value === "string" || typeof value === "number" || typeof value === "boolean"
        ? String(value)
        : JSON.stringify(value);
    return `- ${key}: ${rendered}`;
  });
  return `Submitted form:\n${lines.join("\n")}`;
}
