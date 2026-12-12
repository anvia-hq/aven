import type { AnyTool } from "@anvia/core";
import { projectSubagentEvent } from "@aven/agents/projection";
import { subagentTools } from "@aven/agents/subagents";
import { clip } from "@aven/agents/tool-projection";
import { asRecord, errorMessage } from "@aven/agents/values";
import type { RunSubagent } from "@aven/agents/tools/types";
import type { RunEvent } from "@aven/protocol/types";
import type { CreateSubagent } from "../types";

const WRITE_TOOLS = new Set(["edit", "write_file"]);

export function subagentRunner(
  tools: readonly AnyTool[],
  create: CreateSubagent,
  emit: (event: RunEvent) => void,
): RunSubagent {
  return async ({ type, prompt }, { index, abortSignal }) => {
    const started = Date.now();
    let turns = 0;
    let toolsCalled = 0;
    const filesChanged = new Set<string>();
    const end = (status: "done" | "error", output: string) =>
      emit({ type: "subagent", index, event: { type: "end", status, output: clip(output) } });
    try {
      const agent = create({
        type,
        id: `subagent-${type}-${index}`,
        tools: subagentTools(type, tools),
      });
      const stream = agent.stream({ prompt, abortSignal });
      for await (const event of stream) {
        if (event.type === "turn_end") turns += 1;

        if (event.type === "tool_call") {
          toolsCalled += 1;

          if (WRITE_TOOLS.has(event.toolCall.toolName)) {
            const path = asRecord(event.toolCall.input).path;

            if (typeof path === "string" && path) filesChanged.add(path);
          }
        }

        const projected = projectSubagentEvent(event, index);

        if (projected) emit(projected);
      }
      const outcome = await stream.result;

      if (outcome.type !== "response") {
        throw new Error(
          outcome.type === "blocked"
            ? `The subagent was blocked: ${outcome.reason}`
            : "The subagent stopped to ask a question, which it cannot do",
        );
      }

      end("done", outcome.text);
      return {
        output: outcome.text,
        turns,
        toolsCalled,
        durationMs: Date.now() - started,
        filesChanged: [...filesChanged],
      };
    } catch (error) {
      end("error", errorMessage(error));
      throw error;
    }
  };
}
