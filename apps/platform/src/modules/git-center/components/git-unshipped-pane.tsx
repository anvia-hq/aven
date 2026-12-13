import {
  IconAlertTriangle,
  IconExternalLink,
  IconFolder,
  IconGitBranch,
  IconMessageCircle,
  IconRocket,
  IconTrash,
} from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { cn } from "cn";
import type { KeyboardEvent } from "react";

import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { Spinner } from "@aven/ui/spinner";
import { ActionTooltip } from "@/components/action-tooltip";
import { shortTimeAgo } from "@/lib/format";
import { DiffStat } from "@/modules/diff/components/diff-stat";

import { isUnshippedThread, isWipDirty, wipTotalFiles } from "../graph-rows";
import type {
  GitCenterInspector,
  GitCenterOverview,
  GitCenterTarget,
  GitHygieneSummary,
} from "../types";

type Props = {
  overview: GitCenterOverview;
  target: GitCenterTarget;
  inspector: GitCenterInspector;
  hygiene: GitHygieneSummary;
  busyAction: string | null;
  onSelectWorkspace: (target: GitCenterTarget) => void;
  onShipThread: (threadId: string) => void;
  onOpenHygiene: () => void;
};

function handleRowKeyDown(event: KeyboardEvent<HTMLDivElement>, activate: () => void) {
  if (event.target !== event.currentTarget) return;

  if (event.key === "Enter" || event.key === " ") {
    event.preventDefault();
    activate();
  }
}

export function GitUnshippedPane({
  overview,
  target,
  inspector,
  hygiene,
  busyAction,
  onSelectWorkspace,
  onShipThread,
  onOpenHygiene,
}: Props) {
  const isLive = overview.mode === "live";
  const projectDirty = isWipDirty(overview.wip);
  const projectFiles = wipTotalFiles(overview.wip);
  const showProjectRow =
    isLive && (projectDirty || overview.conflicts !== null || overview.ahead > 0);

  const threadRows = overview.threads.filter(isUnshippedThread);

  const hasItems = showProjectRow || threadRows.length > 0;
  const busy = busyAction !== null;

  return (
    <div className="flex h-full min-h-0 flex-col bg-background">
      {isLive && hygiene.totalCount > 0 && (
        <div className="flex shrink-0 items-center justify-between gap-2 border-b border-border/60 bg-muted/25 px-3 py-2 text-xs">
          <div className="flex min-w-0 items-center gap-1.5 text-muted-foreground">
            <IconTrash className="size-3.5 shrink-0" />
            <span className="truncate">
              {hygiene.totalCount} stale branch{hygiene.totalCount === 1 ? "" : "es"} / worktree
              {hygiene.totalCount === 1 ? "" : "s"} can be cleaned up
            </span>
          </div>
          <Button variant="outline" size="xs" disabled={busy} onClick={onOpenHygiene}>
            Clean up
          </Button>
        </div>
      )}

      <div className="min-h-0 flex-1 overflow-y-auto">
        {!hasItems ? (
          <div className="flex h-full flex-col items-center justify-center gap-1.5 p-6 text-center">
            <IconRocket className="size-7 text-muted-foreground/40" />
            <div className="text-xs font-medium text-foreground">All caught up</div>
            <p className="max-w-xs text-xs text-muted-foreground">
              {isLive
                ? "No uncommitted files or unshipped thread branches in this repository."
                : "No active thread workspaces with unshipped changes are online right now."}
            </p>
          </div>
        ) : (
          <div className="divide-y divide-border/40">
            {showProjectRow && (
              <div
                role="button"
                tabIndex={0}
                className={cn(
                  "flex cursor-pointer items-start gap-2.5 px-3 py-2.5 text-left transition-colors outline-none hover:bg-accent/40 focus-visible:ring-1 focus-visible:ring-ring focus-visible:ring-inset",
                  inspector.kind === "wip" &&
                    target.kind === "project" &&
                    "bg-accent/70 shadow-[inset_2px_0_0_0_var(--primary)]",
                )}
                onClick={() => onSelectWorkspace({ kind: "project" })}
                onKeyDown={(e) => handleRowKeyDown(e, () => onSelectWorkspace({ kind: "project" }))}
              >
                <IconFolder className="mt-0.5 size-4 shrink-0 text-primary" />
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-1.5">
                    <span className="truncate text-[0.8125rem] font-medium text-foreground">
                      Project Working Tree
                    </span>
                    {overview.headBranch && (
                      <Badge variant="secondary" className="h-4 px-1.5 font-mono text-[0.625rem]">
                        <IconGitBranch className="mr-0.5 size-2.5" />
                        {overview.headBranch}
                      </Badge>
                    )}
                  </div>
                  <div className="mt-1 flex flex-wrap items-center gap-1.5 text-[0.6875rem] text-muted-foreground">
                    {overview.conflicts && (
                      <Badge variant="destructive" className="h-4 gap-0.5 px-1.5 text-[0.625rem]">
                        <IconAlertTriangle className="size-2.5" />
                        <span>{overview.conflicts.files.length} conflicts</span>
                      </Badge>
                    )}
                    {projectFiles > 0 && (
                      <span className="font-mono tabular-nums">
                        {projectFiles} file{projectFiles === 1 ? "" : "s"}
                      </span>
                    )}
                    {overview.ahead > 0 && (
                      <span className="font-mono tabular-nums">↑{overview.ahead} unpushed</span>
                    )}
                    {(overview.wip.additions > 0 || overview.wip.deletions > 0) && (
                      <DiffStat
                        additions={overview.wip.additions}
                        deletions={overview.wip.deletions}
                      />
                    )}
                  </div>
                </div>
              </div>
            )}

            {threadRows.map((thread) => {
              const selected =
                inspector.kind === "wip" &&
                target.kind === "thread" &&
                target.threadId === thread.id;
              const dirtyCount = wipTotalFiles(thread.wip);

              return (
                <div
                  key={thread.id}
                  role="button"
                  tabIndex={0}
                  className={cn(
                    "group flex cursor-pointer items-start gap-2.5 px-3 py-2.5 text-left transition-colors outline-none hover:bg-accent/40 focus-visible:ring-1 focus-visible:ring-ring focus-visible:ring-inset",
                    selected && "bg-accent/70 shadow-[inset_2px_0_0_0_var(--primary)]",
                  )}
                  onClick={() => onSelectWorkspace({ kind: "thread", threadId: thread.id })}
                  onKeyDown={(e) =>
                    handleRowKeyDown(e, () =>
                      onSelectWorkspace({ kind: "thread", threadId: thread.id }),
                    )
                  }
                >
                  <div className="mt-0.5 shrink-0">
                    {thread.running ? (
                      <Spinner className="size-4" />
                    ) : (
                      <IconMessageCircle className="size-4 text-primary" />
                    )}
                  </div>

                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-1.5">
                      <span className="min-w-0 flex-1 truncate text-[0.8125rem] font-medium text-foreground">
                        {thread.title}
                      </span>
                      <ActionTooltip label="Open thread">
                        <Link
                          to="/threads/$threadId"
                          params={{ threadId: thread.id }}
                          aria-label={`Open thread ${thread.title}`}
                          onClick={(e) => e.stopPropagation()}
                          className="shrink-0 p-0.5 text-muted-foreground opacity-0 transition-opacity group-hover:opacity-100 focus-visible:opacity-100 hover:text-foreground"
                        >
                          <IconExternalLink className="size-3.5" />
                        </Link>
                      </ActionTooltip>
                    </div>

                    <div className="mt-1 flex flex-wrap items-center gap-1.5 text-[0.6875rem] text-muted-foreground">
                      {thread.branch && (
                        <Badge
                          variant="secondary"
                          className="h-4 max-w-44 truncate px-1.5 font-mono text-[0.625rem]"
                        >
                          {thread.branch}
                        </Badge>
                      )}
                      {thread.conflicts && (
                        <Badge variant="destructive" className="h-4 gap-0.5 px-1.5 text-[0.625rem]">
                          <IconAlertTriangle className="size-2.5" />
                          <span>{thread.conflicts.files.length} conflicts</span>
                        </Badge>
                      )}
                      {dirtyCount > 0 && (
                        <span className="font-mono tabular-nums">
                          {dirtyCount} file{dirtyCount === 1 ? "" : "s"}
                        </span>
                      )}
                      {thread.ahead > 0 && (
                        <span className="font-mono tabular-nums">↑{thread.ahead}</span>
                      )}
                      {(thread.wip.additions > 0 || thread.wip.deletions > 0) && (
                        <DiffStat
                          additions={thread.wip.additions}
                          deletions={thread.wip.deletions}
                        />
                      )}
                      <span className="font-mono text-[0.625rem] opacity-75 tabular-nums">
                        {shortTimeAgo(thread.updatedAt)}
                      </span>
                    </div>
                  </div>

                  {thread.canMutate && !thread.running && (
                    <Button
                      size="xs"
                      variant="outline"
                      disabled={busy}
                      className="mt-0.5 shrink-0 gap-1"
                      onClick={(e) => {
                        e.stopPropagation();
                        onShipThread(thread.id);
                      }}
                    >
                      <IconRocket className="size-3" />
                      <span>Ship</span>
                    </Button>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
}
