import { IconCopy, IconExternalLink, IconSparkles } from "@tabler/icons-react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Button } from "@aven/ui/button";
import { Skeleton } from "@aven/ui/skeleton";
import { shortTimeAgo } from "@/lib/format";
import { DiffStat } from "@/modules/diff/components/diff-stat";

import type { GitCenterCommitDetail } from "../types";
import { GitDiffViewer } from "./git-diff-viewer";

type Props = {
  commit: GitCenterCommitDetail | null;
  loading: boolean;
  busyAction: string | null;
  onSelectCommit: (sha: string) => void;
  onStartThreadFromRef: (ref: string) => void;
  onCopySha: (sha: string) => void;
};

export function GitCommitInspector({
  commit,
  loading,
  busyAction,
  onSelectCommit,
  onStartThreadFromRef,
  onCopySha,
}: Props) {
  if (loading && !commit) {
    return (
      <div className="flex flex-col gap-3 p-4">
        <Skeleton className="h-5 w-3/4" />
        <Skeleton className="h-4 w-1/2" />
        <Skeleton className="h-64 w-full" />
      </div>
    );
  }

  if (!commit) {
    return (
      <div className="flex flex-1 items-center justify-center p-6 text-xs text-muted-foreground">
        Select a commit from History to inspect its diff.
      </div>
    );
  }

  const busy = busyAction !== null;

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex flex-col gap-2.5 border-b border-border/70 bg-muted/15 px-4 py-3">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0 flex-1">
            <h3 className="text-sm leading-snug font-semibold text-foreground">{commit.message}</h3>
            {commit.body && (
              <pre className="mt-1.5 max-h-28 overflow-y-auto font-sans text-xs leading-relaxed whitespace-pre-wrap text-muted-foreground">
                {commit.body}
              </pre>
            )}
          </div>
          {commit.url && (
            <ActionTooltip label="Open commit on GitHub">
              <a
                href={commit.url}
                target="_blank"
                rel="noreferrer noopener"
                aria-label="Open commit on GitHub"
                className="shrink-0 rounded-md p-1 text-muted-foreground transition-colors hover:bg-accent hover:text-foreground"
              >
                <IconExternalLink className="size-4" />
              </a>
            </ActionTooltip>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-x-2 gap-y-1 text-[0.6875rem] text-muted-foreground">
          <ActionTooltip label={`Copy full SHA (${commit.sha})`}>
            <Button
              variant="secondary"
              size="xs"
              className="h-5 gap-1 px-1.5 font-mono text-[0.6875rem]"
              onClick={() => onCopySha(commit.sha)}
            >
              <span>{commit.sha.slice(0, 10)}</span>
              <IconCopy className="size-3 opacity-70" />
            </Button>
          </ActionTooltip>
          {commit.author && <span className="font-medium text-foreground/85">{commit.author}</span>}
          {commit.date && <span>· {shortTimeAgo(commit.date)}</span>}
          <span className="font-mono">
            · {commit.filesChanged} file{commit.filesChanged === 1 ? "" : "s"}{" "}
            <DiffStat additions={commit.additions} deletions={commit.deletions} />
          </span>
        </div>

        {commit.parents.length > 0 && (
          <div className="flex flex-wrap items-center gap-1 text-[0.6875rem] text-muted-foreground">
            <span>Parents</span>
            {commit.parents.map((parent) => (
              <Button
                key={parent}
                variant="outline"
                size="xs"
                className="h-5 px-1.5 font-mono text-[0.625rem]"
                onClick={() => onSelectCommit(parent)}
              >
                {parent.slice(0, 7)}
              </Button>
            ))}
          </div>
        )}

        <div className="flex flex-wrap items-center gap-1.5 pt-0.5">
          <Button size="xs" disabled={busy} onClick={() => onStartThreadFromRef(commit.sha)}>
            <IconSparkles className="size-3.5" />
            <span>Start Thread</span>
          </Button>
        </div>
      </div>

      <GitDiffViewer
        patch={commit.patch}
        truncated={commit.truncated}
        emptyMessage="This commit has no text diff."
        resetKey={commit.sha}
      />
    </div>
  );
}
