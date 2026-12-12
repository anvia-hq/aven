import { createTool } from "@anvia/core";
import { z } from "zod";

import { SANDBOX_PATHS } from "../sandbox-paths";
import type { SandboxPaths } from "../types";
import type { ComputerHost } from "./types";

export const COMPUTER_STATUS_TOOL_NAME = "computer_status";
export const COMPUTER_WAKE_TOOL_NAME = "computer_wake";

export function createComputerTools(host: ComputerHost, options?: { paths?: SandboxPaths }) {
  const workspace = options?.paths?.workspace ?? SANDBOX_PATHS.workspace;
  const status = createTool({
    name: COMPUTER_STATUS_TOOL_NAME,
    description:
      "Say whether your computer, where your commands, files and processes are, is asleep, waking or awake. Your command and file tools start it themselves, so you need this only to know before you rely on something that was running in it.",
    inputSchema: z.object({}),
    async handler() {
      return `Computer state: ${await host.status()}.`;
    },
  });
  const wake = createTool({
    name: COMPUTER_WAKE_TOOL_NAME,
    description:
      "Wake your computer and wait until it is awake. It answers at once when the computer is awake already. Your command and file tools wake it themselves, so call this only when you want it up before you need it.",
    inputSchema: z.object({}),
    async handler() {
      const { before, state } = await host.wake();

      if (state !== "awake") {
        return `Computer wake requested (was ${before}), current state is ${state}.`;
      }

      if (before === "asleep") {
        return `The computer was asleep and is awake now. What was running in it before has stopped; ${workspace} is as you left it.`;
      }

      if (before === "waking") {
        return `The computer finished waking and is awake now; ${workspace} is ready.`;
      }

      return "The computer was already awake.";
    },
  });
  return [status, wake] as const;
}
