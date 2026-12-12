import { posix } from "node:path";

import type { AnyTool } from "@anvia/core";
import { createSandboxTools, type SandboxRuntime } from "@anvia/sandbox";
import { SANDBOX_TOOL_NAMES } from "@aven/agents/sandbox-tools";
import { createEditTool } from "@aven/agents/tools/edit";
import { createFindTool } from "@aven/agents/tools/find";
import { createGlobTool } from "@aven/agents/tools/glob";
import { createGrepTool } from "@aven/agents/tools/grep";
import { createShowArtifactTool } from "@aven/agents/tools/show-artifact";
import { createTodoTools } from "@aven/agents/tools/todo";
import { createViewImageTool } from "@aven/agents/tools/view-image";
import { createWebFetchTool } from "@aven/agents/tools/web-fetch";
import { asRecord } from "@aven/agents/values";

import type { ArtifactStore } from "../files/artifacts";
import { withBackground } from "./background-command";
import { wrapTools } from "./wrap-tools";

const EXEC_DEFAULT_TIMEOUT_MS = 2 * 60_000;
const READ_FILE_MAX_LINES = 10_000;
const READ_FILE_MAX_BYTES = 65_536;
const MAX_LIST_FILES = 1_000;
const HOST_SANDBOX_TOOL_NAMES = [
  "exec_command",
  "read_file",
  "write_file",
  "list_files",
  "start_process",
  "list_processes",
  "read_process_logs",
  "stop_process",
  "wait_for_port",
] as const;

function numberLines(content: string, startLine: number) {
  if (!content) return "";

  const lines = content.match(/[^\n]*\n|[^\n]+$/g) ?? [];
  return lines.map((line, index) => `${startLine + index}: ${line}`).join("");
}

function withReadFileVisibility(tool: AnyTool, sandbox: SandboxRuntime): AnyTool {
  const [wrapped] = wrapTools([tool], async (inner, args, context) => {
    const parsed = inner.parseInput ? inner.parseInput(args as never) : args;
    const input = asRecord(parsed);
    const path = typeof input.path === "string" ? input.path : undefined;

    if (!path) return inner.call(parsed as never, context);

    const startLine = typeof input.startLine === "number" ? input.startLine : undefined;
    const lineCount = typeof input.lineCount === "number" ? input.lineCount : undefined;
    const page = (await sandbox.readTextFilePage({
      path,
      startLine,
      lineCount,
      maxBytes: READ_FILE_MAX_BYTES,
      abortSignal: context?.abortSignal,
    })) as Record<string, unknown>;
    const rawContent = typeof page.content === "string" ? page.content : "";
    const effectiveStart = typeof page.startLine === "number" ? page.startLine : (startLine ?? 1);
    const endLine = typeof page.endLine === "number" ? page.endLine : null;
    const truncated = page.truncated === true;
    let nextStartLine: number | null = null;

    if (typeof page.nextStartLine === "number") nextStartLine = page.nextStartLine;
    else if (truncated) nextStartLine = endLine !== null ? endLine + 1 : effectiveStart;

    const out: Record<string, unknown> = {
      ...page,
      path,
      content: numberLines(rawContent, effectiveStart),
      startLine: effectiveStart,
      endLine,
      nextStartLine,
    };

    if (typeof page.totalLines === "number") out.totalLines = page.totalLines;

    if (typeof page.sizeBytes === "number") out.sizeBytes = page.sizeBytes;

    return out;
  });
  return wrapped!;
}

function withWriteFileVisibility(tool: AnyTool, sandbox: SandboxRuntime): AnyTool {
  const [wrapped] = wrapTools([tool], async (inner, args, context) => {
    const input = asRecord(args);
    const path = typeof input.path === "string" ? input.path : undefined;
    const content = typeof input.content === "string" ? input.content : undefined;
    let existed: boolean | undefined;

    if (path) {
      const normalized = path.replaceAll("\\", "/").replace(/\/+$/, "");
      const dir = posix.dirname(normalized);
      const base = posix.basename(normalized);
      try {
        const entries = await sandbox.listFiles({ path: dir || "." });
        existed = entries.some((entry) => posix.basename(entry.path) === base);
      } catch (error) {
        if (/enoent|no such file|not found/i.test(String(error))) existed = false;
      }
    }

    const result = await inner.call(args, context);

    if (typeof result !== "object" || result === null || Array.isArray(result)) return result;

    const out: Record<string, unknown> = {
      ...asRecord(result),
    };

    if (existed !== undefined) out.created = !existed;

    if (content !== undefined) {
      out.linesWritten = (content.match(/[^\n]*\n|[^\n]+$/g) ?? []).length;
    }

    return out;
  });
  return wrapped!;
}

function withExecVisibility(tool: AnyTool, sandbox: SandboxRuntime): AnyTool {
  const [wrapped] = wrapTools([tool], async (inner, args, context) => {
    const input = asRecord(args);
    const result = await inner.call(args, context);

    if (typeof result !== "object" || result === null || Array.isArray(result)) return result;

    const record = asRecord(result);
    const cwd = typeof input.cwd === "string" && input.cwd ? input.cwd : sandbox.workdir;
    const out: Record<string, unknown> = {
      ...record,
      cwd,
    };

    if (record.status === "timed_out") {
      out.timeoutMs =
        typeof input.timeoutMs === "number" ? input.timeoutMs : EXEC_DEFAULT_TIMEOUT_MS;
    }

    return out;
  });
  return wrapped!;
}

function withListFilesVisibility(tool: AnyTool): AnyTool {
  const [wrapped] = wrapTools([tool], async (inner, args, context) => {
    const result = await inner.call(args, context);

    if (typeof result !== "object" || result === null || Array.isArray(result)) return result;

    const record = asRecord(result);

    if (!Array.isArray(record.entries)) return result;

    const sorted = [...record.entries].sort((a, b) =>
      String(asRecord(a).path ?? "").localeCompare(String(asRecord(b).path ?? "")),
    );
    const totalEntries = sorted.length;
    const truncated = totalEntries > MAX_LIST_FILES;
    return {
      ...record,
      entries: truncated ? sorted.slice(0, MAX_LIST_FILES) : sorted,
      totalEntries,
      truncated,
    };
  });
  return wrapped!;
}

function withProcessLogsVisibility(tool: AnyTool, sandbox: SandboxRuntime): AnyTool {
  const [wrapped] = wrapTools([tool], async (inner, args, context) => {
    const input = asRecord(args);
    const processId = typeof input.processId === "string" ? input.processId : undefined;
    const [result, processes] = await Promise.all([
      inner.call(args, context),
      processId ? sandbox.listProcesses().catch(() => []) : Promise.resolve([]),
    ]);

    if (typeof result !== "object" || result === null || Array.isArray(result)) return result;

    const info = processId ? processes.find((entry) => entry.id === processId) : undefined;

    if (!info) return result;

    const out: Record<string, unknown> = {
      ...asRecord(result),
      status: info.status,
    };

    if (info.exitCode !== undefined) out.exitCode = info.exitCode;

    if (info.endedAt !== undefined) out.endedAt = info.endedAt;

    return out;
  });
  return wrapped!;
}

function withWaitForPortVisibility(tool: AnyTool, sandbox: SandboxRuntime): AnyTool {
  const decoder = new TextDecoder();
  return {
    name: tool.name,
    requiresApproval: tool.requiresApproval,
    async definition(prompt) {
      const base = await tool.definition(prompt);
      const properties = asRecord(base.parameters.properties);
      return {
        ...base,
        parameters: {
          ...base.parameters,
          properties: {
            ...properties,
            processId: {
              type: "string",
              description:
                "Optional background process id to watch: fails immediately with its exit code and stderr tail if the process exits before the port opens.",
            },
          },
        },
      } as typeof base;
    },
    parseInput(args) {
      const { processId, ...rest } = asRecord(args);
      const parsed = tool.parseInput ? asRecord(tool.parseInput(rest as never)) : rest;

      if (typeof processId === "string" && processId) return { ...parsed, processId };

      return parsed;
    },
    async call(args, context) {
      const { processId, ...rest } = asRecord(args);

      if (typeof processId !== "string" || !processId) return tool.call(rest, context);

      const controller = new AbortController();
      const parentAbort = () => controller.abort(context?.abortSignal?.reason);
      context?.abortSignal?.addEventListener("abort", parentAbort, { once: true });

      if (context?.abortSignal?.aborted) parentAbort();

      let exitedMessage: string | undefined;
      let done = false;
      let timer: ReturnType<typeof setTimeout> | undefined;
      const checkExited = async () => {
        if (done || controller.signal.aborted) return;

        const processes = await sandbox.listProcesses().catch(() => []);
        const proc = processes.find((entry) => entry.id === processId);

        if (!proc || proc.status === "running") return;

        const logs = await sandbox
          .readProcessLogs({ processId, tailBytes: 2_000 })
          .catch(() => null);
        const stderr = logs ? decoder.decode(logs.stderr).trim() : "";
        const stdout = logs ? decoder.decode(logs.stdout).trim() : "";
        const tail = [stderr, stdout].filter(Boolean).join("\n");
        const code = proc.exitCode !== undefined ? ` with exit code ${proc.exitCode}` : "";
        exitedMessage = `Process ${processId} ${proc.status}${code} before port opened${tail ? `:\n${tail}` : ""}`;
        controller.abort(new Error(exitedMessage));
      };
      const schedule = () => {
        if (done || controller.signal.aborted) return;

        timer = setTimeout(() => {
          void checkExited().finally(schedule);
        }, 500);
      };
      try {
        await checkExited();

        if (exitedMessage) throw new Error(exitedMessage);

        schedule();
        return await tool.call(rest, { ...context, abortSignal: controller.signal });
      } catch (error) {
        if (exitedMessage) throw new Error(exitedMessage, { cause: error });

        throw error;
      } finally {
        done = true;

        if (timer) clearTimeout(timer);

        context?.abortSignal?.removeEventListener("abort", parentAbort);
      }
    },
  };
}

export function sandboxTools(
  sandbox: SandboxRuntime,
  thread: { id: string; artifacts: Pick<ArtifactStore, "save"> },
): readonly AnyTool[] {
  const tools =
    sandbox.provider === "directory" || sandbox.provider === "machine"
      ? HOST_SANDBOX_TOOL_NAMES
      : SANDBOX_TOOL_NAMES;
  const own = createSandboxTools({
    sandbox,
    tools,
    exec: { defaultTimeoutMs: EXEC_DEFAULT_TIMEOUT_MS },
    readFile: { maxLineCount: READ_FILE_MAX_LINES },
  });
  const start = own.find((tool) => tool.name === "start_process");
  return [
    ...own.map((tool) => {
      if (tool.name === "exec_command") {
        const execWithMeta = withExecVisibility(tool, sandbox);
        return start ? withBackground(execWithMeta, start) : execWithMeta;
      }

      if (tool.name === "read_file") return withReadFileVisibility(tool, sandbox);

      if (tool.name === "write_file") return withWriteFileVisibility(tool, sandbox);

      if (tool.name === "list_files") return withListFilesVisibility(tool);

      if (tool.name === "read_process_logs") return withProcessLogsVisibility(tool, sandbox);

      if (tool.name === "wait_for_port") return withWaitForPortVisibility(tool, sandbox);

      return tool;
    }),
    createEditTool(sandbox),
    createGrepTool(sandbox),
    createFindTool(sandbox),
    createGlobTool(sandbox),
    createWebFetchTool(),
    ...createTodoTools(),
    createViewImageTool(sandbox),
    createShowArtifactTool({
      readFile: (options) => sandbox.readFile(options),
      save: (bytes, mediaType) => thread.artifacts.save(thread.id, bytes, mediaType),
    }),
  ];
}

export async function hasRunningProcesses(sandbox: SandboxRuntime) {
  const processes = await sandbox.listProcesses();
  return processes.some((process) => process.status === "running");
}
