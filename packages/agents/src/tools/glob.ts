import { createTool } from "@anvia/core";
import { z } from "zod";

import {
  DEFAULT_RESULTS,
  listing,
  listPaths,
  MAX_RESULTS,
  searchRoot,
} from "../internal/search-paths";
import type { SearchableFiles } from "./types";

export const GLOB_TOOL_NAME = "glob";

export function createGlobTool(files: SearchableFiles) {
  return createTool({
    name: GLOB_TOOL_NAME,
    description:
      "List files whose path matches a glob pattern, such as `src/**/*.ts` or `**/*.test.tsx`. The pattern matches relative to `path` (or the workspace when `path` is omitted), and returned paths are always workspace-relative, sorted, skipping .git and node_modules. Use it when you know the shape of the path; use `find` to look for a name.",
    inputSchema: z.object({
      pattern: z
        .string()
        .min(1)
        .describe("Glob pattern, matched against the path, e.g. `src/**/*.ts`."),
      path: z
        .string()
        .optional()
        .describe("Single folder to search, relative to the workspace (default: the workspace)."),
      maxResults: z
        .int()
        .min(1)
        .max(MAX_RESULTS)
        .optional()
        .describe(`Paths to return (default ${DEFAULT_RESULTS}).`),
    }),
    async handler({ pattern, path, maxResults = DEFAULT_RESULTS }, context) {
      const matcher = new Bun.Glob(pattern);
      const { paths, timedOut, truncated, stderr } = await listPaths(files, {
        root: searchRoot(files.workdir, path),
        type: "file",
        abortSignal: context?.abortSignal,
      });
      const matches = paths.flatMap((entry) =>
        matcher.match(entry.relative) ? [entry.workspacePath] : [],
      );
      const cut = timedOut || truncated;

      if (matches.length === 0 && !cut && !stderr) return "No files match.";

      return listing(matches, maxResults, { timedOut, truncated, stderr });
    },
  });
}
