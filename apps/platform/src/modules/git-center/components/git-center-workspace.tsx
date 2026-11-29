import {
  IconArrowDown,
  IconArrowUp,
  IconCircleFilled,
  IconCloudDownload,
  IconDots,
  IconEye,
  IconGitBranch,
  IconGitPullRequest,
  IconHistory,
  IconRefresh,
  IconRocket,
  IconTrash,
} from "@tabler/icons-react";
import { cn } from "cn";
import { useEffect, useMemo, useRef, useState } from "react";

import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@aven/ui/dropdown-menu";
import {
  ResizableHandle,
  ResizablePanel,
  ResizablePanelGroup,
  useDefaultLayout,
} from "@aven/ui/resizable";
import { Skeleton } from "@aven/ui/skeleton";
import { safeStorage } from "@aven/ui/use-local-storage";
import { useMediaQuery } from "@aven/ui/use-media-query";

import { buildGraphRows, computeHygiene, countUnshippedItems, isWipDirty } from "../graph-rows";
import { useGitCenter } from "../hooks/use-git-center";
import { useGitPullRequest } from "../hooks/use-git-pull-request";
import type { GitCenterModeReason, GitCenterView, GitConfirmRequest } from "../types";
import { GitCommitInspector } from "./git-commit-inspector";
import { ConfirmGitActionDialog, CreatePrDialog, HygieneDialog } from "./git-dialogs";
import { GitGraphPane } from "./git-graph-pane";
import { GitPrInspector } from "./git-pr-inspector";
import { GitPullQueue } from "./git-pull-queue";
import { GitUnshippedPane } from "./git-unshipped-pane";
import { GitWipInspector } from "./git-wip-inspector";

type Props = {
  projectId: string;
};

const HANDLE_CLASS =
  "w-px bg-border/70 transition-colors hover:bg-primary/50 data-[resize-handle-active]:bg-primary/70 after:w-2.5";

const REASON_LABEL: Record<GitCenterModeReason, string> = {
  ok: "Live",
  runner_offline: "Runner offline",
  runner_outdated: "Update runner",
  github_only: "GitHub",
  not_a_repo: "Not a git repo",
};

export function GitCenterWorkspace({ projectId }: Props) {
  const wide = useMediaQuery("(min-width: 1024px)");
  const center = useGitCenter(projectId);
  const pr = useGitPullRequest(
    projectId,
    center.inspector.kind === "pr" ? center.inspector.number : null,
    center.refresh,
  );

  const [hygieneOpen, setHygieneOpen] = useState(false);
  const [createPrOpen, setCreatePrOpen] = useState(false);
  const [confirmRequest, setConfirmRequest] = useState<GitConfirmRequest | null>(null);
  const initializedProjectRef = useRef<string | null>(null);

  const layout = useDefaultLayout({
    id: "aven.git-center.two-pane",
    panelIds: ["queue", "inspector"],
    storage: safeStorage,
  });

  const graph = useMemo(
    () =>
      center.overview ? buildGraphRows(center.overview, center.commits) : { rows: [], lanes: 1 },
    [center.commits, center.overview],
  );
  const hygiene = useMemo(
    () =>
      center.overview
        ? computeHygiene(center.overview)
        : { mergedBranches: [], goneBranches: [], removableWorktrees: [], totalCount: 0 },
    [center.overview],
  );
  const unshippedCount = useMemo(
    () => (center.overview ? countUnshippedItems(center.overview) : 0),
    [center.overview],
  );

  useEffect(() => {
    const overview = center.overview;

    if (!overview || initializedProjectRef.current === projectId) return;

    initializedProjectRef.current = projectId;

    if (overview.pulls.length > 0) {
      center.setView("pulls");
      center.setInspector({ kind: "pr", number: overview.pulls[0]!.number });
      return;
    }

    if (unshippedCount > 0) {
      center.setView("unshipped");
      const dirtyProject =
        overview.mode === "live" &&
        (isWipDirty(overview.wip) || overview.conflicts !== null || overview.ahead > 0);

      if (dirtyProject) {
        center.setTarget({ kind: "project" });
        center.setInspector({ kind: "wip" });
        return;
      }

      const firstThread = overview.threads.find(
        (t) => isWipDirty(t.wip) || t.conflicts !== null || t.ahead > 0,
      );

      if (firstThread) {
        center.setTarget({ kind: "thread", threadId: firstThread.id });
        center.setInspector({ kind: "wip" });
      }

      return;
    }

    if (!overview.project.repoFullName) {
      center.setView("history");
      return;
    }

    center.setView("pulls");
  }, [center, projectId, unshippedCount]);

  useEffect(() => {
    if (
      center.view === "history" &&
      center.commits.length > 0 &&
      center.inspector.kind === "wip" &&
      center.overview?.mode !== "live"
    ) {
      center.setInspector({ kind: "commit", sha: center.commits[0]!.sha });
    }
  }, [center]);

  if (center.loading && !center.overview) {
    return (
      <div className="flex h-[calc(100svh-var(--mobile-chrome))] min-w-0 flex-col overflow-hidden bg-background md:h-svh">
        <div className="flex h-11 shrink-0 items-center gap-3 border-b border-border/70 px-3">
          <Skeleton className="h-5 w-32" />
          <Skeleton className="h-6 w-56" />
        </div>
        <div className="flex min-h-0 flex-1 gap-4 p-4">
          <Skeleton className="h-full w-1/2" />
          <Skeleton className="h-full w-1/2" />
        </div>
      </div>
    );
  }

  if (!center.overview) {
    return (
      <div className="flex h-[calc(100svh-var(--mobile-chrome))] min-w-0 flex-col items-center justify-center bg-background p-6 text-sm text-muted-foreground md:h-svh">
        {center.error ?? "Could not load repository."}
      </div>
    );
  }

  const overview = center.overview;
  const isLive = overview.mode === "live";
  const busy = center.busyAction !== null;
  const hasGithub = Boolean(overview.project.repoFullName);
  const selectedPrKey =
    center.inspector.kind === "pr" ? `${projectId}#${center.inspector.number}` : null;

  const switchView = (next: GitCenterView) => {
    center.setView(next);

    if (next === "pulls" && overview.pulls[0] && center.inspector.kind !== "pr") {
      center.setInspector({ kind: "pr", number: overview.pulls[0].number });
    } else if (next === "unshipped") {
      center.setInspector({ kind: "wip" });
    } else if (next === "history" && center.commits[0] && center.inspector.kind !== "commit") {
      center.setInspector({ kind: "commit", sha: center.commits[0].sha });
    }
  };

  const leftPane = (
    <div className="flex h-full min-h-0 flex-col">
      {center.view === "pulls" && (
        <GitPullQueue
          pulls={overview.pulls}
          selectedKey={selectedPrKey}
          githubConnected={overview.githubConnected}
          busyKey={center.busyAction}
          emptyTitle={hasGithub ? "No open pull requests" : "Not connected to GitHub"}
          emptyDescription={
            hasGithub
              ? "Ship a thread or open a pull request to see it in the merge queue."
              : "Switch to Unshipped or History to inspect this local repository."
          }
          onSelect={(pull) => center.setInspector({ kind: "pr", number: pull.number })}
          onMerge={(pull) => void center.quickMergePull(pull)}
          onUpdateBranch={(pull) => void center.quickUpdatePullBranch(pull)}
          onFixCi={(pull) =>
            void center.handoff({
              kind: "fix_ci",
              pullNumber: pull.number,
              branch: pull.head,
            })
          }
          onAddressReviews={(pull) =>
            void center.handoff({
              kind: "address_reviews",
              pullNumber: pull.number,
              branch: pull.head,
            })
          }
          onResolveConflicts={(pull) =>
            void center.handoff({
              kind: "resolve_pr_conflicts",
              pullNumber: pull.number,
              branch: pull.head,
              base: pull.base,
            })
          }
        />
      )}

      {center.view === "unshipped" && (
        <GitUnshippedPane
          overview={overview}
          target={center.target}
          inspector={center.inspector}
          hygiene={hygiene}
          busyAction={center.busyAction}
          onSelectWorkspace={(nextTarget) => {
            center.setTarget(nextTarget);
            center.setInspector({ kind: "wip" });
          }}
          onShipThread={(threadId) => void center.handoff({ kind: "ship_thread", threadId })}
          onOpenHygiene={() => setHygieneOpen(true)}
        />
      )}

      {center.view === "history" && (
        <GitGraphPane
          rows={graph.rows}
          lanes={graph.lanes}
          branches={overview.branches}
          loading={center.commitsLoading}
          hasMore={center.commitsHasMore}
          loadingMore={center.loadingMoreCommits}
          filters={center.filters}
          inspector={center.inspector}
          target={center.target}
          onChangeFilters={center.setFilters}
          onSelectTarget={center.setTarget}
          onSelectInspector={center.setInspector}
          onLoadMore={center.loadMoreCommits}
          onStartThreadFromRef={(ref) => void center.handoff({ kind: "start_from_ref", ref })}
          onCopySha={center.copySha}
        />
      )}
    </div>
  );

  const inspectorPane = (
    <section className="flex h-full min-h-0 min-w-0 flex-col bg-background">
      {center.inspector.kind === "pr" && (
        <GitPrInspector
          data={pr.data}
          loading={pr.loading}
          busy={pr.busy || busy}
          logsByCheck={pr.logsByCheck}
          loadingCheckId={pr.loadingCheckId}
          onLoadCheckLogs={pr.loadCheckLogs}
          onReview={pr.review}
          onMerge={pr.merge}
          onUpdateBranch={pr.updateBranch}
          onSetState={pr.setState}
          onFixCiWithAgent={(pullNumber, branch, checkName, logSnippet) =>
            void center.handoff({ kind: "fix_ci", pullNumber, branch, checkName, logSnippet })
          }
          onAddressReviewsWithAgent={(pullNumber, branch) =>
            void center.handoff({ kind: "address_reviews", pullNumber, branch })
          }
          onResolveConflictsWithAgent={(pullNumber, branch, base) =>
            void center.handoff({ kind: "resolve_pr_conflicts", pullNumber, branch, base })
          }
        />
      )}

      {center.inspector.kind === "wip" && (
        <GitWipInspector
          workspace={center.workspace}
          loading={center.workspaceLoading}
          isLive={isLive}
          busyAction={center.busyAction}
          selectedFile={center.selectedFile}
          onSelectFile={center.setSelectedFile}
          onAction={(action) => center.runAction(action)}
          onConfirmDiscard={(paths) =>
            setConfirmRequest({
              title: `Discard changes in ${paths.length} file(s)?`,
              description: `This permanently reverts unstaged changes in: ${paths.join(", ")}`,
              confirmLabel: "Discard changes",
              action: { op: "discard", paths },
              target: center.target,
            })
          }
          onResolveConflictsWithAgent={(operation, files, threadId) =>
            void center.handoff({ kind: "resolve_conflicts", operation, files, threadId })
          }
        />
      )}

      {center.inspector.kind === "commit" && (
        <GitCommitInspector
          commit={center.commitDetail}
          loading={center.commitLoading}
          busyAction={center.busyAction}
          onSelectCommit={(sha) => center.setInspector({ kind: "commit", sha })}
          onStartThreadFromRef={(ref) => void center.handoff({ kind: "start_from_ref", ref })}
          onCopySha={center.copySha}
        />
      )}
    </section>
  );

  const navItems: {
    id: GitCenterView;
    label: string;
    count?: number;
    icon: typeof IconGitPullRequest;
  }[] = [
    { id: "pulls", label: "Pull Requests", count: overview.pulls.length, icon: IconGitPullRequest },
    { id: "unshipped", label: "Unshipped", count: unshippedCount, icon: IconRocket },
    { id: "history", label: "History", icon: IconHistory },
  ];

  return (
    <div className="flex h-[calc(100svh-var(--mobile-chrome))] min-w-0 flex-col overflow-hidden bg-background md:h-svh">
      <header className="flex h-11 shrink-0 items-center gap-2 border-b border-border/70 bg-background px-3">
        <div className="flex min-w-0 items-center gap-2">
          <span className="truncate text-sm font-semibold text-foreground">
            {overview.project.name}
          </span>
          {isLive && overview.headBranch && (
            <Badge
              variant="secondary"
              className="hidden h-5 max-w-40 gap-1 px-1.5 font-mono text-[11px] font-normal sm:inline-flex"
              title={overview.headBranch}
            >
              <IconGitBranch className="size-3 shrink-0 text-primary" />
              <span className="truncate">{overview.headBranch}</span>
            </Badge>
          )}
        </div>

        <div
          role="tablist"
          aria-label="Git Center views"
          className="ml-1 flex items-center gap-0.5 rounded-lg bg-muted/50 p-0.5"
        >
          {navItems.map((item) => {
            const Icon = item.icon;
            const active = center.view === item.id;
            return (
              <Button
                key={item.id}
                role="tab"
                aria-selected={active}
                variant={active ? "secondary" : "ghost"}
                size="xs"
                className={cn(
                  "h-6 gap-1.5 rounded-md px-2 text-xs font-normal",
                  active
                    ? "bg-background font-medium text-foreground shadow-2xs"
                    : "text-muted-foreground hover:text-foreground",
                )}
                onClick={() => switchView(item.id)}
              >
                <Icon className="size-3.5 shrink-0" />
                <span>{item.label}</span>
                {item.count !== undefined && item.count > 0 && (
                  <span className="font-mono text-[10px] opacity-75 tabular-nums">
                    {item.count}
                  </span>
                )}
              </Button>
            );
          })}
        </div>

        <div className="ml-auto flex shrink-0 items-center gap-1.5">
          {isLive && overview.behind > 0 && (
            <Button
              variant="outline"
              size="xs"
              disabled={busy}
              onClick={() => void center.runAction({ op: "pull", strategy: "ff-only" })}
            >
              <IconArrowDown className="size-3.5" />
              <span className="font-mono tabular-nums">Pull ↓{overview.behind}</span>
            </Button>
          )}

          {isLive && overview.ahead > 0 && (
            <Button
              variant="outline"
              size="xs"
              disabled={busy}
              onClick={() => void center.runAction({ op: "push" })}
            >
              <IconArrowUp className="size-3.5" />
              <span className="font-mono tabular-nums">Push ↑{overview.ahead}</span>
            </Button>
          )}

          {hasGithub && (
            <Button
              variant="outline"
              size="xs"
              disabled={busy}
              onClick={() => setCreatePrOpen(true)}
            >
              <IconGitPullRequest className="size-3.5" />
              <span>New PR</span>
            </Button>
          )}

          <Badge
            variant="outline"
            className="hidden h-6 shrink-0 gap-1.5 px-2 text-[0.6875rem] font-normal sm:inline-flex"
          >
            {isLive ? (
              <IconCircleFilled className="size-2 text-success" />
            ) : (
              <IconEye className="size-3 text-muted-foreground" />
            )}
            <span>{REASON_LABEL[overview.modeReason]}</span>
          </Badge>

          {isLive && (
            <DropdownMenu>
              <DropdownMenuTrigger
                render={
                  <Button
                    variant="ghost"
                    size="icon-sm"
                    aria-label="More repository actions"
                    disabled={busy}
                  />
                }
              >
                <IconDots className="size-4" />
              </DropdownMenuTrigger>
              <DropdownMenuContent align="end">
                <DropdownMenuItem
                  onClick={() => void center.runAction({ op: "fetch", prune: true })}
                >
                  <IconCloudDownload className="size-3.5" />
                  <span>Fetch &amp; prune</span>
                </DropdownMenuItem>
                <DropdownMenuItem
                  onClick={() => void center.runAction({ op: "pull", strategy: "rebase" })}
                >
                  <IconArrowDown className="size-3.5" />
                  <span>Pull (rebase)</span>
                </DropdownMenuItem>
                <DropdownMenuItem
                  onClick={() => void center.runAction({ op: "push", setUpstream: true })}
                >
                  <IconArrowUp className="size-3.5" />
                  <span>Push &amp; set upstream</span>
                </DropdownMenuItem>
                <DropdownMenuSeparator />
                <DropdownMenuItem onClick={() => setHygieneOpen(true)}>
                  <IconTrash className="size-3.5" />
                  <span>
                    Cleanup branches{hygiene.totalCount > 0 ? ` (${hygiene.totalCount})` : ""}
                  </span>
                </DropdownMenuItem>
              </DropdownMenuContent>
            </DropdownMenu>
          )}

          <Button
            variant="ghost"
            size="icon-sm"
            aria-label="Refresh Git Center"
            title="Refresh Git Center"
            onClick={center.refresh}
          >
            <IconRefresh className={cn("size-3.5", center.refreshing && "animate-spin")} />
          </Button>
        </div>
      </header>

      <div className="flex min-h-0 flex-1 overflow-hidden">
        {wide ? (
          <ResizablePanelGroup
            orientation="horizontal"
            defaultLayout={layout.defaultLayout}
            onLayoutChanged={layout.onLayoutChanged}
          >
            <ResizablePanel id="queue" defaultSize="46" minSize="30" maxSize="65">
              {leftPane}
            </ResizablePanel>
            <ResizableHandle withHandle className={HANDLE_CLASS} />
            <ResizablePanel id="inspector" defaultSize="54" minSize="35">
              {inspectorPane}
            </ResizablePanel>
          </ResizablePanelGroup>
        ) : (
          <div className="flex min-h-0 flex-1 flex-col overflow-hidden">
            <div className="min-h-0 flex-1 overflow-hidden">{leftPane}</div>
            <div className="h-[48%] shrink-0 overflow-hidden border-t border-border/70">
              {inspectorPane}
            </div>
          </div>
        )}
      </div>

      <CreatePrDialog
        open={createPrOpen}
        defaultHead={overview.headBranch ?? ""}
        defaultBase={overview.defaultBranch ?? "main"}
        onOpenChange={setCreatePrOpen}
        onSubmit={async (input) => {
          const created = await pr.createPull(input);

          if (created) {
            center.setView("pulls");
            center.setInspector({ kind: "pr", number: created.number });
          }
        }}
      />

      <HygieneDialog
        open={hygieneOpen}
        hygiene={hygiene}
        onOpenChange={setHygieneOpen}
        onRunAction={(action) => center.runAction(action, { kind: "project" })}
      />

      <ConfirmGitActionDialog
        request={confirmRequest}
        onClose={() => setConfirmRequest(null)}
        onConfirm={(req) => void center.runAction(req.action, req.target)}
      />
    </div>
  );
}
