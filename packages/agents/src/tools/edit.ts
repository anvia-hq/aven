import { createTool } from "@anvia/core";
import { z } from "zod";

import { resolveWorkspacePath } from "../internal/search-paths";
import type { EditableFiles } from "./types";

export const EDIT_TOOL_NAME = "edit";

const MAX_LINE_LIST = 10;
const CONTEXT_LINES = 2;

function matchLineNumbers(text: string, search: string) {
  const lines: number[] = [];
  let line = 1;
  let scanned = 0;

  for (let at = text.indexOf(search); at !== -1; at = text.indexOf(search, at + search.length)) {
    for (let i = scanned; i < at; i += 1) {
      if (text.charCodeAt(i) === 10) line += 1;
    }

    scanned = at;
    lines.push(line);
  }

  return lines;
}

function formatLineNumbers(lines: readonly number[]) {
  if (lines.length <= MAX_LINE_LIST) return lines.join(", ");

  return `${lines.slice(0, MAX_LINE_LIST).join(", ")} (+${lines.length - MAX_LINE_LIST} more)`;
}

function notFoundHint(text: string, oldString: string) {
  const normalizedText = text.replaceAll("\r\n", "\n");
  const normalizedOld = oldString.replaceAll("\r\n", "\n");

  if (normalizedText.includes(normalizedOld)) {
    const usesCrlf = text.includes("\r\n");
    return usesCrlf
      ? " (line endings differ: file uses CRLF)"
      : " (line endings differ: file uses LF)";
  }

  const firstOldLine = normalizedOld
    .split("\n")
    .map((line) => line.trim())
    .find((line) => line.length >= 6);

  if (!firstOldLine) return "";

  const fileLines = normalizedText.split("\n");
  const near = fileLines.findIndex((line) => line.trim().includes(firstOldLine));

  if (near === -1) return "";

  return ` (similar text near line ${near + 1}; check whitespace and indentation)`;
}

function contextSnippet(text: string, startOffset: number, insertedLength: number) {
  const rawLines = text.split("\n");
  const lines = text.endsWith("\n") ? rawLines.slice(0, -1) : rawLines;
  let startLine = 1;
  for (let i = 0; i < startOffset; i += 1) {
    if (text.charCodeAt(i) === 10) startLine += 1;
  }

  const scanEnd =
    insertedLength > 0 && text.charCodeAt(startOffset + insertedLength - 1) === 10
      ? startOffset + insertedLength - 1
      : startOffset + insertedLength;
  let endLine = startLine;
  for (let i = startOffset; i < scanEnd; i += 1) {
    if (text.charCodeAt(i) === 10) endLine += 1;
  }

  const maxLine = Math.max(1, lines.length);
  startLine = Math.min(startLine, maxLine);
  endLine = Math.min(endLine, maxLine);
  const from = Math.max(1, startLine - CONTEXT_LINES);
  const to = Math.min(lines.length, endLine + CONTEXT_LINES);
  const snippet = lines
    .slice(from - 1, to)
    .map((line, index) => `${from + index}: ${line}`)
    .join("\n");
  return { startLine, endLine, snippet };
}

export function createEditTool(files: EditableFiles) {
  return createTool({
    name: EDIT_TOOL_NAME,
    description:
      "Replace exact text in a file. `oldString` must match the file exactly (including whitespace) and be unique unless `replaceAll` is true. Read the file first so the text is accurate.",
    inputSchema: z.object({
      path: z.string().min(1).describe("File to edit."),
      oldString: z
        .string()
        .min(1, "oldString must not be empty; use `write_file` to create files")
        .describe("Exact text to find."),
      newString: z.string().describe("Replacement text; must differ from oldString."),
      replaceAll: z.boolean().optional().describe("Replace every occurrence (default false)."),
    }),
    async handler({ path, oldString, newString, replaceAll = false }, context) {
      if (oldString === "") {
        throw new Error("oldString must not be empty; use `write_file` to create files");
      }

      if (oldString === newString) throw new Error("oldString and newString are identical");

      const target = resolveWorkspacePath(files.workdir, path);
      const abortSignal = context?.abortSignal;
      const text = await files.readTextFile({ path: target, abortSignal });

      const firstMatch = text.indexOf(oldString);
      const matchLines = firstMatch === -1 ? [] : matchLineNumbers(text, oldString);
      const count = matchLines.length;

      if (count === 0) {
        throw new Error(`oldString was not found in ${target}${notFoundHint(text, oldString)}`);
      }

      if (count > 1 && !replaceAll) {
        throw new Error(
          `oldString matches ${count} places in ${target} (lines ${formatLineNumbers(matchLines)}); add surrounding context to make it unique, or set replaceAll`,
        );
      }

      const next = replaceAll
        ? text.split(oldString).join(newString)
        : text.slice(0, firstMatch) + newString + text.slice(firstMatch + oldString.length);
      await files.writeTextFile({ path: target, text: next, abortSignal });

      if (replaceAll) {
        return `Edited ${target}: ${count} replacement(s) at lines ${formatLineNumbers(matchLines)}`;
      }

      const { startLine, endLine, snippet } = contextSnippet(next, firstMatch, newString.length);
      const range = startLine === endLine ? `line ${startLine}` : `lines ${startLine}-${endLine}`;
      return `Edited ${target} (${range}): 1 replacement(s)\n${snippet}`;
    },
  });
}
