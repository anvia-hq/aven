import { BRANCH_PREFIX_MAX, DEFAULT_BRANCH_PREFIX } from "@aven/protocol/thread-branch";
import { Input } from "@aven/ui/input";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";

import { useBranchPrefix } from "../hooks/use-branch-prefix";

export function BranchPrefixSection() {
  const branch = useBranchPrefix();

  return (
    <SettingsSection title="Threads">
      <SettingsRow
        title="Branch prefix"
        description={`Prefix for new thread branches (preview: ${branch.previewPrefix}/f7eed298). Existing threads keep their branch.`}
      >
        <Input
          aria-label="Branch prefix"
          placeholder={DEFAULT_BRANCH_PREFIX}
          maxLength={BRANCH_PREFIX_MAX}
          disabled={branch.saving}
          className="w-44 font-mono text-xs"
          value={branch.text}
          onChange={(event) => branch.setText(event.target.value)}
          onBlur={() => void branch.commit()}
          onKeyDown={(event) => {
            if (event.key === "Enter") event.currentTarget.blur();
          }}
        />
      </SettingsRow>
    </SettingsSection>
  );
}
