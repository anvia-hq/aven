import { ActionTooltip } from "@/components/action-tooltip";
import { Button } from "@aven/ui/button";
import { FLOATING_BUTTON } from "@/lib/floating-button";

import type { ThreadDiff } from "../types";
import { DiffStat } from "./diff-stat";

type Props = { diff: ThreadDiff; onOpen: () => void };

export function ChangesBadge({ diff, onOpen }: Props) {
  if (!diff.loaded || diff.problem) return null;

  if (diff.available === false) return null;

  if (diff.fileCount === 0) return null;

  const counted = diff.additions > 0 || diff.deletions > 0;
  return (
    <ActionTooltip label="Unshipped changes — click to inspect diff">
      <Button
        variant="outline"
        size="sm"
        className={FLOATING_BUTTON}
        aria-label="Changes not shipped yet"
        onClick={onOpen}
      >
        {counted ? (
          <DiffStat additions={diff.additions} deletions={diff.deletions} />
        ) : (
          fileCount(diff.fileCount)
        )}
      </Button>
    </ActionTooltip>
  );
}

function fileCount(files: number) {
  return `${files} ${files === 1 ? "file" : "files"}`;
}
