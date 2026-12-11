import { useEffect, useRef, useState } from "react";

import {
  COMPACT_TOKENS,
  DEFAULT_CUSTOM_COMPACT_TOKENS,
  parseCompactionTokens,
} from "@aven/protocol/compaction";
import type { CompactionMode } from "@aven/protocol/types";
import { Input } from "@aven/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";
import { toast } from "@aven/ui/toast";

import { useCanManageProject } from "../hooks/use-can-manage-project";
import { useProjects } from "../hooks/use-projects";
import type { Project } from "../types";

const INHERIT = "__inherit__";

type OptionValue = typeof INHERIT | CompactionMode;

const OPTIONS: readonly { value: OptionValue; label: string }[] = [
  { value: INHERIT, label: "Use personal setting" },
  { value: "auto", label: "Automatic (70% of context)" },
  { value: "custom", label: "After token limit" },
  { value: "disabled", label: "Disabled" },
];

function summaryFor(project: Project) {
  if (project.compactionMode === "disabled") return "Disabled";

  if (project.compactionMode === "auto") return "Automatic (70% of context)";

  if (project.compactionMode === "custom" && project.compactionAfterTokens !== null) {
    return `After ${project.compactionAfterTokens.toLocaleString()} tokens`;
  }

  return "Use personal setting";
}

export function ProjectCompaction({ project, className }: { project: Project; className: string }) {
  const canManage = useCanManageProject(project);
  const { setCompaction } = useProjects();
  const [text, setText] = useState(project.compactionAfterTokens?.toString() ?? "");
  const currentValue: OptionValue = project.compactionMode ?? INHERIT;
  const modeRef = useRef<OptionValue>(currentValue);

  useEffect(() => {
    modeRef.current = currentValue;
    setText(project.compactionAfterTokens?.toString() ?? "");
  }, [currentValue, project.compactionAfterTokens]);

  if (!canManage) {
    return (
      <div className={className}>
        <dt className="text-muted-foreground">Auto-compaction</dt>
        <dd className="text-right text-xs text-foreground">{summaryFor(project)}</dd>
      </div>
    );
  }

  const commitTokens = async () => {
    if (modeRef.current !== "custom") return;

    const parsed = parseCompactionTokens(text);

    if (parsed === null) {
      setText((project.compactionAfterTokens ?? DEFAULT_CUSTOM_COMPACT_TOKENS).toString());
      toast.add({
        title: "Invalid token limit",
        description: `Enter a whole number between ${COMPACT_TOKENS.min.toLocaleString()} and ${COMPACT_TOKENS.max.toLocaleString()}.`,
        type: "error",
      });
      return;
    }

    if (parsed === project.compactionAfterTokens) return;

    await setCompaction(project, "custom", parsed);
  };

  return (
    <div className={className}>
      <dt className="flex min-w-0 flex-col">
        <span className="text-muted-foreground">Auto-compaction</span>
        <span className="text-xs text-muted-foreground/70">
          Override how threads in this project fold earlier turns into a summary. Claude and Codex
          threads keep their own compaction.
        </span>
      </dt>
      <dd className="-mr-2.5 flex flex-wrap items-center justify-end gap-2">
        <Select
          items={[...OPTIONS]}
          value={currentValue}
          onValueChange={(next) => {
            if (!next || next === currentValue) return;

            modeRef.current = next as OptionValue;

            if (next === INHERIT) {
              void setCompaction(project, null, null);
              return;
            }

            if (next === "custom") {
              const tokens = project.compactionAfterTokens ?? DEFAULT_CUSTOM_COMPACT_TOKENS;
              setText(tokens.toString());
              void setCompaction(project, "custom", tokens);
              return;
            }

            void setCompaction(project, next as CompactionMode, null);
          }}
        >
          <SelectTrigger
            aria-label="Auto-compaction"
            className="border-transparent bg-transparent hover:bg-muted dark:border-transparent dark:bg-transparent dark:hover:bg-muted"
          >
            <SelectValue />
          </SelectTrigger>
          <SelectContent className="max-w-md">
            {OPTIONS.map((option) => (
              <SelectItem key={option.value} value={option.value}>
                {option.label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
        {currentValue === "custom" && (
          <Input
            type="number"
            inputMode="numeric"
            aria-label={`Compact threads in ${project.name} after this many tokens`}
            className="w-32"
            min={COMPACT_TOKENS.min}
            max={COMPACT_TOKENS.max}
            step={1000}
            value={text}
            onChange={(event) => setText(event.target.value)}
            onBlur={() => void commitTokens()}
            onKeyDown={(event) => {
              if (event.key === "Enter") event.currentTarget.blur();
            }}
          />
        )}
      </dd>
    </div>
  );
}
