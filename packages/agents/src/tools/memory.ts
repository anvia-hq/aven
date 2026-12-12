import { createTool } from "@anvia/core";
import { MEMORY_NOTE_MAX, MEMORY_ROOT } from "@aven/protocol/memory";
import { z } from "zod";

import { required } from "../internal/required";
import type { MemoryHost } from "./types";
import type { MemoryCommand } from "@aven/protocol/types";

export const MEMORY_TOOL_NAME = "memory";

export const memorySchema = z.object({
  command: z
    .enum(["view", "search", "create", "str_replace", "insert", "delete", "rename"])
    .describe("What to do."),
  path: z
    .string()
    .optional()
    .describe(
      `The folder or note, as ${MEMORY_ROOT}/<folder>/<name>.md; ${MEMORY_ROOT} itself lists your folders. Required for every command except rename (optional folder scope for search).`,
    ),
  query: z
    .string()
    .trim()
    .min(1)
    .max(500)
    .optional()
    .describe("For search: case-insensitive text to search across note names and contents."),
  view_range: z
    .tuple([z.int(), z.int()])
    .optional()
    .describe("For view of a note: 1-based [firstLine, lastLine] inclusive, -1 for the end."),
  file_text: z
    .string()
    .max(MEMORY_NOTE_MAX)
    .optional()
    .describe(
      `For create: the whole note (max ${MEMORY_NOTE_MAX} chars). Replaces a note of that name.`,
    ),
  old_str: z.string().optional().describe("For str_replace: text that is in the note once."),
  new_str: z
    .string()
    .optional()
    .describe("For str_replace: required replacement text (pass empty string to delete)."),
  insert_line: z
    .int()
    .min(0)
    .optional()
    .describe("For insert: the 0-based line to insert after, 0 for the top."),
  insert_text: z.string().optional().describe("For insert: the lines to insert."),
  old_path: z.string().optional().describe("For rename: the note as it is."),
  new_path: z
    .string()
    .optional()
    .describe("For rename: where it goes, which may be another of your folders."),
});

type MemoryInput = z.infer<typeof memorySchema>;

export function memoryCommandOf(input: MemoryInput): MemoryCommand {
  switch (input.command) {
    case "view":
      return { command: "view", path: required(input, "path"), viewRange: input.view_range };
    case "search": {
      const cmd: Extract<MemoryCommand, { command: "search" }> = {
        command: "search",
        query: required(input, "query"),
      };

      if (input.path) cmd.path = input.path;

      return cmd;
    }
    case "create":
      return {
        command: "create",
        path: required(input, "path"),
        fileText: required(input, "file_text"),
      };
    case "str_replace":
      return {
        command: "str_replace",
        path: required(input, "path"),
        oldStr: required(input, "old_str"),
        newStr: required(input, "new_str"),
      };
    case "insert":
      return {
        command: "insert",
        path: required(input, "path"),
        insertLine: required(input, "insert_line"),
        insertText: required(input, "insert_text"),
      };
    case "delete":
      return { command: "delete", path: required(input, "path") };
    case "rename":
      return {
        command: "rename",
        oldPath: required(input, "old_path"),
        newPath: required(input, "new_path"),
      };
  }
}

export function createMemoryTool(host: MemoryHost) {
  return createTool({
    name: MEMORY_TOOL_NAME,
    description: `Your memory: notes that outlive this conversation, kept as files in ${MEMORY_ROOT}. view lists a folder or shows a note with 1-based numbered lines; search finds text across notes; create writes a note (up to ${MEMORY_NOTE_MAX} chars, replacing one of that name); str_replace, insert, delete and rename change one. It is not a file system: the sandbox's commands cannot reach it.`,
    inputSchema: memorySchema,
    async handler(input) {
      return host(memoryCommandOf(input));
    },
  });
}
