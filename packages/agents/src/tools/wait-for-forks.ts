import { createTool } from "@anvia/core";
import { z } from "zod";

import { MAX_WAIT_SECONDS, realClock } from "../internal/clock";
import { errorMessage } from "../values";
import type { Clock } from "./types";
import type { ForkView } from "@aven/protocol/types";

export const WAIT_FOR_FORKS_TOOL_NAME = "wait_for_forks";

const DEFAULT_WAIT_SECONDS = 120;
const POLL_MS = 5000;
const REPORT_MAX = 2000;

const seconds = (ms: number) => Math.round(ms / 1000);

export const forkState = (
  fork: Pick<ForkView, "running" | "error" | "stopped" | "awaitingAnswer">,
) => {
  if (fork.running) return "running";

  if (fork.awaitingAnswer) return "awaiting user answer";

  if (fork.error) return `failed (${fork.error})`;

  if (fork.stopped) return "cancelled";

  return "completed";
};

export function createWaitForForksTool(
  look: (id: string) => Promise<ForkView>,
  clock: Clock = realClock,
) {
  return createTool({
    name: WAIT_FOR_FORKS_TOOL_NAME,
    description: `Wait for forks of this thread (from fork_thread) to stop working. It returns as soon as none of the forks given is working any more (completed, failed, cancelled, or awaiting user answer), or after \`timeoutSeconds\` (up to ${MAX_WAIT_SECONDS}), whichever is first; if some are still working then, call it again. Use it when the user asked you to take the forks' work or open pull requests: wait, then take each one's changes with take_fork_changes. Do not wait with \`sleep\` in a command.`,
    inputSchema: z.object({
      ids: z.array(z.uuid()).min(1).max(12).describe("The ids fork_thread gave you."),
      timeoutSeconds: z
        .int()
        .min(1)
        .max(MAX_WAIT_SECONDS)
        .optional()
        .describe(`How long to wait at most; ${DEFAULT_WAIT_SECONDS} when not given.`),
    }),
    async handler({ ids, timeoutSeconds = DEFAULT_WAIT_SECONDS }, context) {
      const uniqueIds = [...new Set(ids)];
      const started = clock.now();
      const deadline = started + timeoutSeconds * 1000;
      for (;;) {
        context?.abortSignal?.throwIfAborted();
        const settled = await Promise.allSettled(uniqueIds.map(look));
        const working = settled.filter(
          (entry) => entry.status === "fulfilled" && entry.value.running,
        ).length;
        const waited = seconds(clock.now() - started);

        if (working === 0 || clock.now() >= deadline) {
          const summary =
            working === 0
              ? `All ${uniqueIds.length} forks have stopped working after ${waited}s.`
              : `${working} of ${uniqueIds.length} forks are still working after ${waited}s.`;
          const entries = settled.map((entry, index) => {
            if (entry.status === "rejected") {
              return `- ${uniqueIds[index]} [error: ${errorMessage(entry.reason)}]`;
            }

            const fork = entry.value;
            const state = forkState(fork);
            const report = fork.lastMessage.trim();
            const clipped =
              report.length > REPORT_MAX
                ? `… (${report.length - REPORT_MAX} earlier chars omitted; pass fullMessage: true to fork_status for full report)\n${report.slice(-REPORT_MAX)}`
                : report;
            return clipped
              ? `- ${fork.id} (${fork.title}) [${state}]\n  ${clipped.replaceAll("\n", "\n  ")}`
              : `- ${fork.id} (${fork.title}) [${state}]`;
          });
          return `${summary}\n${entries.join("\n")}`;
        }

        await clock.sleep(Math.min(POLL_MS, deadline - clock.now()), context?.abortSignal);
      }
    },
  });
}
