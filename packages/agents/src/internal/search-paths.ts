import { posix } from "node:path";

import type { SearchableFiles } from "../tools/types";

export const SEARCH_TIMEOUT_MS = 30_000;

export const SKIPPED_DIRECTORIES = [".git", "node_modules"] as const;

export const DEFAULT_RESULTS = 100;

export const MAX_RESULTS = 500;

const decoder = new TextDecoder();

export function resolveWorkspacePath(
  workdir: string,
  input: string | undefined,
  options: { allowRoot?: boolean; escapeDash?: boolean } = {},
) {
  const raw = input ?? (options.allowRoot ? "." : "");
  const normalized = posix.normalize(raw.replaceAll("\\", "/"));
  const inside = posix.isAbsolute(normalized) ? posix.relative(workdir, normalized) : normalized;

  if (inside === ".." || inside.startsWith("../")) {
    throw new Error(
      options.allowRoot
        ? `Path is outside the workspace: ${input}`
        : `Path is not a file inside the workspace: ${input}`,
    );
  }

  if (inside === "" || inside === ".") {
    if (!options.allowRoot) {
      throw new Error(`Path is not a file inside the workspace: ${input}`);
    }

    return ".";
  }

  return options.escapeDash && inside.startsWith("-") ? `./${inside}` : inside;
}

export const searchRoot = (workdir: string, path: string | undefined) =>
  resolveWorkspacePath(workdir, path, { allowRoot: true, escapeDash: true });

const TYPE_TESTS = { file: ["-type", "f"], directory: ["-type", "d"], any: [] } as const;

const SKIP_TEST = SKIPPED_DIRECTORIES.flatMap((name) => ["-o", "-name", name]).slice(1);

export async function listPaths(
  files: SearchableFiles,
  options: {
    root: string;
    type: "file" | "directory" | "any";
    namePattern?: string | undefined;
    maxDepth?: number | undefined;
    abortSignal?: AbortSignal | undefined;
  },
) {
  const depth = options.maxDepth === undefined ? [] : ["-maxdepth", String(options.maxDepth)];
  const nameFilter = options.namePattern ? ["-iname", options.namePattern] : [];
  const result = await files.exec({
    command: "find",
    args: [
      options.root,
      ...depth,
      "(",
      ...SKIP_TEST,
      ")",
      "-prune",
      "-o",
      ...TYPE_TESTS[options.type],
      ...nameFilter,
      "-print",
    ],
    cwd: files.workdir,
    timeoutMs: SEARCH_TIMEOUT_MS,
    abortSignal: options.abortSignal,
  });
  const text = decoder.decode(result.stdout);
  const stderr = decoder.decode(result.stderr).trim();

  if (result.status === "exited" && result.exitCode !== 0 && text === "") {
    throw new Error(stderr || `find exited with ${result.exitCode}`);
  }

  const rootClean =
    options.root === "." ? "" : options.root.replace(/^\.\//, "").replace(/\/$/, "");
  const rawPrefix = options.root === "." ? "./" : `${options.root.replace(/\/$/, "")}/`;
  const paths = text.split("\n").flatMap((line) => {
    if (line === "" || line === options.root) return [];

    const relative = line.startsWith(rawPrefix)
      ? line.slice(rawPrefix.length)
      : line.replace(/^\.\//, "");
    const workspacePath = rootClean ? `${rootClean}/${relative}` : relative;
    return [{ relative, workspacePath }];
  });

  return {
    paths,
    timedOut: result.status === "timed_out",
    truncated: result.stdoutTruncated,
    stderr,
  };
}

export function withNotes(shown: readonly string[], notes: readonly string[]) {
  const present = notes.filter(Boolean);
  const lines = [...shown];

  if (present.length) lines.push(`[${present.join("; ")}; narrow the search]`);

  return lines.join("\n");
}

export function listing(
  paths: string[],
  limit: number,
  options: { timedOut: boolean; truncated: boolean; stderr?: string },
) {
  const sorted = [...paths].sort();
  const warning = options.stderr ? `stderr: ${options.stderr.split("\n")[0]}` : "";

  return withNotes(sorted.slice(0, limit), [
    sorted.length > limit ? `${sorted.length - limit} more not shown` : "",
    options.timedOut ? `the directory listing timed out after ${SEARCH_TIMEOUT_MS / 1000}s` : "",
    options.truncated ? "the directory listing exceeded output limit" : "",
    warning,
  ]);
}
