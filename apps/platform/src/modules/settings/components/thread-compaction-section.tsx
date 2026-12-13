import { COMPACT_TOKENS } from "@aven/protocol/compaction";
import type { CompactionMode } from "@aven/protocol/types";
import { Input } from "@aven/ui/input";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";

import { useThreadCompaction } from "../hooks/use-thread-compaction";

const COMPACTION_OPTIONS: readonly { value: CompactionMode; label: string }[] = [
  { value: "auto", label: "Automatic (70% of context)" },
  { value: "custom", label: "After token limit" },
  { value: "disabled", label: "Disabled" },
];

export function ThreadCompactionSection() {
  const compaction = useThreadCompaction();

  return (
    <SettingsSection title="Threads">
      <SettingsRow
        title="Auto-compaction"
        description="Summarize older turns when context fills up. Projects can override."
      >
        <div className="flex flex-wrap items-center gap-2">
          <Select
            items={[...COMPACTION_OPTIONS]}
            value={compaction.mode}
            onValueChange={(value) => {
              if (value) void compaction.chooseMode(value as CompactionMode);
            }}
          >
            <SelectTrigger aria-label="Auto-compaction">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {COMPACTION_OPTIONS.map((option) => (
                <SelectItem key={option.value} value={option.value}>
                  {option.label}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          {compaction.mode === "custom" && (
            <Input
              type="number"
              inputMode="numeric"
              aria-label="Compact threads after this many tokens"
              className="w-36"
              min={COMPACT_TOKENS.min}
              max={COMPACT_TOKENS.max}
              step={1000}
              value={compaction.text}
              onChange={(event) => compaction.setText(event.target.value)}
              onBlur={() => void compaction.commitTokens()}
              onKeyDown={(event) => {
                if (event.key === "Enter") event.currentTarget.blur();
              }}
            />
          )}
        </div>
      </SettingsRow>
    </SettingsSection>
  );
}
