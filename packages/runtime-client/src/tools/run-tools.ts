import type { AnyTool } from "@anvia/core";
import { createDefineGoalTool } from "@aven/agents/tools/define-goal";
import { createForkTools } from "@aven/agents/tools/forks";
import { createGitFetchTool } from "@aven/agents/tools/git-fetch";
import { createComputerTools } from "@aven/agents/tools/computer";
import { createCockpitTool } from "@aven/agents/tools/cockpit";
import { createMemoryTool } from "@aven/agents/tools/memory";
import { createSpawnAgentTool } from "@aven/agents/tools/spawn-agent";
import { createSaveEnvironmentTool } from "@aven/agents/tools/save-environment";
import { createViewImageRefusal } from "@aven/agents/tools/view-image";
import { VIEW_IMAGE_TOOL_NAME } from "@aven/protocol/events";

import { fetchBranch } from "../git/fetch-branch";
import { redactingTools } from "../security/secret-redaction";
import { lateBoundTools } from "./late-bound-tools";
import { subagentRunner } from "./subagent-runner";
import type { RunToolsInput } from "../types";

export function toolsForRun({
  sandbox,
  thread,
  tools,
  current,
  model,
  mcp,
  attended,
  repoAccess,
  defineGoal,
  createSubagent,
  emit,
  memory,
  forks,
  initialForks,
  cockpit,
  computer,
  paths,
  redact,
  saveEnvironment,
}: RunToolsInput): AnyTool[] {
  const gitFetch = createGitFetchTool(async (branch) => {
    if (sandbox.fetchBranch) return sandbox.fetchBranch(thread.id, await repoAccess(), branch);

    const root = await sandbox.workspace(thread.id);

    if (!root) throw new Error("The thread has no workspace yet");

    return fetchBranch(root, await repoAccess(), branch);
  });
  const ownComputer = computer ? createComputerTools(computer, { paths }) : [];
  const blind = model?.seesToolImages === false;
  const seenTools = blind ? tools.filter((tool) => tool.name !== VIEW_IMAGE_TOOL_NAME) : tools;
  const extraBound: AnyTool[] = [gitFetch, ...ownComputer];

  if (blind) extraBound.push(createViewImageRefusal(model?.modelId));

  if (mcp) {
    extraBound.push(
      ...lateBoundTools(
        mcp.tools,
        mcp.current,
        (name) => `The MCP server of ${name} is not connected, so it is unavailable`,
      ),
    );
  }

  const redactedExtras = redact ? redactingTools(extraBound, redact) : extraBound;
  const bound: AnyTool[] = [...lateBoundTools(seenTools, current), ...redactedExtras];

  const spawnAgent = createSpawnAgentTool(subagentRunner(bound, createSubagent, emit));
  const notes = memory ? [createMemoryTool(memory)] : [];
  const reading = cockpit ? [createCockpitTool(cockpit, "read")] : [];
  const forking = forks ? createForkTools(forks, { paths, initialForks }) : [];
  const saving = saveEnvironment ? [createSaveEnvironmentTool(saveEnvironment)] : [];
  const topExtras = [spawnAgent, ...notes, ...reading, ...forking, ...saving];
  const redactedTop = redact ? redactingTools(topExtras, redact) : topExtras;
  const withSubagents = [...bound, ...redactedTop];
  return attended ? [...withSubagents, createDefineGoalTool(defineGoal)] : withSubagents;
}
