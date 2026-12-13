import { Agent, createQuestionTool, type AnyTool, type RetrySetting } from "@anvia/core";

import { compactionFor, resolveAgentModel } from "./agent-model";
import { forkInstructions } from "./fork-instruction";
import { environmentInstructions } from "./environment";
import { mcpInstructions } from "./mcp";
import { memoryInstructions } from "./memory";
import { codingInstructions } from "./instruction";
import { CODING_MAX_TURNS } from "./turn-limits";
import { createGenerativeUiTools } from "./tools/generative-ui";
import { createOpenBrowserTool } from "./tools/open-browser";
import { createSecretRequestTool } from "./tools/request-secret";
import { CODING_SUMMARY_INSTRUCTIONS } from "./compaction-instructions";
import { forPaths, SANDBOX_PATHS } from "./sandbox-paths";
import { lensObservability } from "./lens";
import { skillsInstructions } from "./skills";
import { withStrictToolOutput } from "./strict-tool-output";
import { createWebSearchTool } from "./tools/web-search";
import type { MachineProvider, McpNote, ModelSource, SandboxPaths, SkillListing } from "./types";
import type { RunLens, RunMemory, RunWebSearch } from "@aven/protocol/types";

type CodingAgentOptions = ModelSource & {
  tools: readonly AnyTool[];
  webSearch?: RunWebSearch;
  questions?: boolean;
  maxTurns?: number;
  retries?: RetrySetting;
  id?: string;
  instructions?: string;
  skills?: readonly SkillListing[];
  skillsUnavailable?: readonly string[];
  envNames?: readonly string[];
  mcp?: McpNote;
  forks?: boolean;
  memory?: RunMemory;
  project?: string;
  sessionContext?: string;
  runtimeNotices?: readonly string[];
  seesImages?: boolean;
  lens?: RunLens;
  paths?: SandboxPaths;
  machine?: MachineProvider;
  compactAfterTokens?: number | null;
};

function runtimeNoticesBlock(notices: readonly string[] | undefined) {
  if (!notices?.length) return "";

  return [
    "<runtime_notices>",
    ...notices.map((line) => `- ${line.replaceAll("</runtime_notices>", "")}`),
    "</runtime_notices>",
  ].join("\n");
}

export function createCodingAgent(options: CodingAgentOptions) {
  const tools = [...options.tools];

  if (options.webSearch) tools.push(createWebSearchTool({ apiKey: options.webSearch.apiKey }));

  const waitPortTool = tools.find((tool) => tool.name === "wait_for_port");
  const checkPort = waitPortTool
    ? async (port: number, abortSignal?: AbortSignal) => {
        try {
          await waitPortTool.call(
            { containerPort: port, timeoutMs: 500 } as never,
            { abortSignal } as never,
          );
          return true;
        } catch {
          return false;
        }
      }
    : undefined;

  if (options.questions ?? true) {
    tools.push(
      createQuestionTool(),
      createSecretRequestTool(),
      createOpenBrowserTool(checkPort ? { checkPort } : undefined),
      ...createGenerativeUiTools({ interactiveForm: true }),
    );
  }

  const maxTurns = options.maxTurns ?? CODING_MAX_TURNS;
  const agentModel = resolveAgentModel(options);
  const paths = options.paths ?? SANDBOX_PATHS;
  const trusted = forPaths(
    [
      options.instructions ??
        codingInstructions(maxTurns, options.questions ?? true, options.machine, {
          webSearch: Boolean(options.webSearch),
          seesImages: options.seesImages,
        }),
      skillsInstructions(options.skills ?? [], options.skillsUnavailable),
      environmentInstructions(options.envNames ?? []),
      mcpInstructions(options.mcp),
      options.forks ? forkInstructions() : "",
    ]
      .filter(Boolean)
      .join("\n\n"),
    paths,
  );
  const instructions = [
    trusted,
    options.sessionContext ?? "",
    runtimeNoticesBlock(options.runtimeNotices),
    memoryInstructions(options.memory),
    options.project ?? "",
  ]
    .filter(Boolean)
    .join("\n\n");
  const strictTools = tools.map(withStrictToolOutput);
  const agent = new Agent({
    ...agentModel,
    retries: options.retries ?? agentModel.retries,
    id: options.id ?? "coding",
    instructions,
    maxTurns,
    observability: lensObservability(options.lens),
    tools: strictTools,
  });

  return {
    agent,
    compaction: compactionFor(
      options,
      agentModel.model,
      options.compactAfterTokens,
      CODING_SUMMARY_INSTRUCTIONS,
      {
        instructions,
        tools: strictTools,
      },
    ),
  };
}
