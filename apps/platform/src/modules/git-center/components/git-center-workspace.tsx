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
import { useEffect, useMemo, useState } from "react";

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
import { Tabs, TabsList, TabsTrigger } from "@aven/ui/tabs";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";
import { safeStorage } from "@aven/ui/use-local-storage";
import { useMediaQuery } from "@aven/ui/use-media-query";
import { ActionTooltip } from "@/components/action-tooltip";

import {
  buildGraphRows,
  computeHygiene,
  countUnshippedItems,
  isUnshippedThread,
  isWipDirty,
} from "../graph-rows";
import { isGitCenterView, useGitCenter } from "../hooks/use-git-center";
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

const REASON_HINT: Record<GitCenterModeReason, string> = {
  ok: "Connected to runner — staging, committing, pulling, and pushing are enabled",
  runner_offline: "Runner is offline — bring it online to stage, commit, pull, or push",
  runner_outdated: "Update the runner to enable local git actions",
  github_only: "Read-only GitHub view — connect a runner for local git actions",
  not_a_repo: "This folder is not a git repository",
};

export function GitCenterWorkspace({ projectId }: Props) {
  const wide = useMediaQuery("(min-width: 1024px)");
  const center = useGitCenter(projectId);
  const {
    overview,
    hasSavedView,
    view,
    target,
    inspector,
    commits,
    setView,
    setTarget,
    setInspector,
  } = center;
  const pr = useGitPullRequest(
    projectId,
    inspector.kind === "pr" ? inspector.number : null,
    center.refresh,
  );

  const [hygieneOpen, setHygieneOpen] = useState(false);
  const [createPrOpen, setCreatePrOpen] = useState(false);
  const [confirmRequest, setConfirmRequest] = useState<GitConfirmRequest | null>(null);

  const layout = useDefaultLayout({
    id: "aven.git-center.two-pane",
    panelIds: ["queue", "inspector"],
    storage: safeStorage,
  });

  const graph = useMemo(
    () => (overview ? buildGraphRows(overview, commits) : { rows: [], lanes: 1 }),
    [commits, overview],
  );
  const hygiene = useMemo(
    () =>
      overview
        ? computeHygiene(overview)
        : { mergedBranches: [], goneBranches: [], removableWorktrees: [], totalCount: 0 },
    [overview],
  );
  const unshippedCount = useMemo(() => (overview ? countUnshippedItems(overview) : 0), [overview]);

  useEffect(() => {
    if (!overview || hasSavedView) return;

    if (overview.pulls.length > 0) {
      setView("pulls");
      setInspector({ kind: "pr", number: overview.pulls[0]!.number });
      return;
    }

    if (unshippedCount > 0) {
      setView("unshipped");
      const dirtyProject =
        overview.mode === "live" &&
        (isWipDirty(overview.wip) || overview.conflicts !== null || overview.ahead > 0);

      if (dirtyProject) {
        setTarget({ kind: "project" });
        setInspector({ kind: "wip" });
        return;
      }

      const firstThread = overview.threads.find(isUnshippedThread);

      if (firstThread) {
        setTarget({ kind: "thread", threadId: firstThread.id });
        setInspector({ kind: "wip" });
      }

      return;
    }

    if (!overview.project.repoFullName) {
      setView("history");
      return;
    }

    setView("pulls");
  }, [hasSavedView, overview, setInspector, setTarget, setView, unshippedCount]);

  useEffect(() => {
    if (
      view === "history" &&
      commits.length > 0 &&
      inspector.kind === "wip" &&
      target.kind === "project" &&
      overview?.mode !== "live"
    ) {
      setInspector({ kind: "commit", sha: commits[0]!.sha });
    }
  }, [commits, inspector.kind, overview?.mode, setInspector, target.kind, view]);

  if (center.loading && !overview) {
    return (
      <div className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] min-w-0 flex-col overflow-hidden bg-background md:h-(--app-height)">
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

  if (!overview) {
    return (
      <div className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] min-w-0 flex-col items-center justify-center bg-background p-6 text-sm text-muted-foreground md:h-(--app-height)">
        {center.error ?? "Could not load repository."}
      </div>
    );
  }

  const isLive = overview.mode === "live";
  const busy = center.busyAction !== null;
  const hasGithub = Boolean(overview.project.repoFullName);
  const selectedPrKey = inspector.kind === "pr" ? `${projectId}#${inspector.number}` : null;

  const switchView = (next: GitCenterView) => {
    setView(next);

    if (next === "pulls" && overview.pulls[0] && inspector.kind !== "pr") {
      setInspector({ kind: "pr", number: overview.pulls[0].number });
    } else if (next === "unshipped") {
      setInspector({ kind: "wip" });
    } else if (next === "history" && commits[0] && inspector.kind !== "commit") {
      setInspector({ kind: "commit", sha: commits[0].sha });
    }
  };

  const leftPane = (
    <div className="flex h-full min-h-0 flex-col">
      {view === "pulls" && (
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
          onSelect={(pull) => setInspector({ kind: "pr", number: pull.number })}
          onMerge={(pull) => void center.quickMergePull(pull)}
          onUpdateBranch={(pull) => void center.quickUpdatePullBranch(pull)}
          onFixCi={(pull) =>
            void center.handoff(
              {
                kind: "fix_ci",
                pullNumber: pull.number,
                branch: pull.head,
              },
              `${projectId}#${pull.number}`,
            )
          }
          onAddressReviews={(pull) =>
            void center.handoff(
              {
                kind: "address_reviews",
                pullNumber: pull.number,
                branch: pull.head,
              },
              `${projectId}#${pull.number}`,
            )
          }
          onResolveConflicts={(pull) =>
            void center.handoff(
              {
                kind: "resolve_pr_conflicts",
                pullNumber: pull.number,
                branch: pull.head,
                base: pull.base,
              },
              `${projectId}#${pull.number}`,
            )
          }
        />
      )}

      {view === "unshipped" && (
        <GitUnshippedPane
          overview={overview}
          target={target}
          inspector={inspector}
          hygiene={hygiene}
          busyAction={center.busyAction}
          onSelectWorkspace={(nextTarget) => {
            setTarget(nextTarget);
            setInspector({ kind: "wip" });
          }}
          onShipThread={(threadId) => void center.handoff({ kind: "ship_thread", threadId })}
          onOpenHygiene={() => setHygieneOpen(true)}
        />
      )}

      {view === "history" && (
        <GitGraphPane
          rows={graph.rows}
          lanes={graph.lanes}
          branches={overview.branches}
          loading={center.commitsLoading}
          hasMore={center.commitsHasMore}
          loadingMore={center.loadingMoreCommits}
          filters={center.filters}
          inspector={inspector}
          target={target}
          onChangeFilters={center.setFilters}
          onSelectTarget={setTarget}
          onSelectInspector={setInspector}
          onLoadMore={center.loadMoreCommits}
          onStartThreadFromRef={(ref) => void center.handoff({ kind: "start_from_ref", ref })}
          onCopySha={center.copySha}
        />
      )}
    </div>
  );

  const inspectorPane = (
    <section className="flex h-full min-h-0 min-w-0 flex-col bg-background">
      {inspector.kind === "pr" && (
        <GitPrInspector
          key={`${projectId}#${inspector.number}`}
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

      {inspector.kind === "wip" && (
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
              target,
            })
          }
          onResolveConflictsWithAgent={(operation, files, threadId) =>
            void center.handoff({ kind: "resolve_conflicts", operation, files, threadId })
          }
        />
      )}

      {inspector.kind === "commit" && (
        <GitCommitInspector
          commit={center.commitDetail}
          loading={center.commitLoading}
          busyAction={center.busyAction}
          onSelectCommit={(sha) => setInspector({ kind: "commit", sha })}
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
    <div className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] min-w-0 flex-col overflow-hidden bg-background md:h-(--app-height)">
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

        <Tabs
          value={view}
          onValueChange={(next) => {
            if (isGitCenterView(next)) switchView(next);
          }}
          className="ml-1"
        >
          <TabsList aria-label="Git Center views" className="h-7 p-0.5">
            {navItems.map((item) => {
              const Icon = item.icon;
              return (
                <TabsTrigger key={item.id} value={item.id} className="h-6 gap-1.5 px-2 text-xs">
                  <Icon className="size-3.5 shrink-0" />
                  <span>{item.label}</span>
                  {item.count !== undefined && item.count > 0 && (
                    <span className="font-mono text-[10px] opacity-75 tabular-nums">
                      {item.count}
                    </span>
                  )}
                </TabsTrigger>
              );
            })}
          </TabsList>
        </Tabs>

        <div className="ml-auto flex shrink-0 items-center gap-1.5">
          {isLive && overview.behind > 0 && (
            <Button
              variant="outline"
              size="xs"
              disabled={busy}
              onClick={() =>
                void center.runAction({ op: "pull", strategy: "ff-only" }, { kind: "project" })
              }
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
              onClick={() => void center.runAction({ op: "push" }, { kind: "project" })}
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

          <ActionTooltip label={REASON_HINT[overview.modeReason]} className="max-w-72">
            <Badge
              variant="outline"
              tabIndex={0}
              className="hidden h-6 shrink-0 cursor-default gap-1.5 px-2 text-[0.6875rem] font-normal sm:inline-flex"
            >
              {isLive ? (
                <IconCircleFilled className="size-2 text-success" />
              ) : (
                <IconEye className="size-3 text-muted-foreground" />
              )}
              <span>{REASON_LABEL[overview.modeReason]}</span>
            </Badge>
          </ActionTooltip>

          {isLive && (
            <DropdownMenu>
              <Tooltip>
                <TooltipTrigger
                  render={
                    <DropdownMenuTrigger
                      render={
                        <Button
                          variant="ghost"
                          size="icon-sm"
                          aria-label="More repository actions"
                          disabled={busy}
                        />
                      }
                    />
                  }
                >
                  <IconDots className="size-4" />
                </TooltipTrigger>
                <TooltipContent>Repository actions (fetch, rebase, branch cleanup)</TooltipContent>
              </Tooltip>
              <DropdownMenuContent align="end" className="w-auto min-w-48 whitespace-nowrap">
                <DropdownMenuItem
                  onClick={() =>
                    void center.runAction({ op: "fetch", prune: true }, { kind: "project" })
                  }
                >
                  <IconCloudDownload className="size-3.5" />
                  <span>Fetch &amp; prune</span>
                </DropdownMenuItem>
                <DropdownMenuItem
                  onClick={() =>
                    void center.runAction({ op: "pull", strategy: "rebase" }, { kind: "project" })
                  }
                >
                  <IconArrowDown className="size-3.5" />
                  <span>Pull (rebase)</span>
                </DropdownMenuItem>
                <DropdownMenuItem
                  onClick={() =>
                    void center.runAction({ op: "push", setUpstream: true }, { kind: "project" })
                  }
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

          <ActionTooltip label="Refresh Git Center">
            <Button
              variant="ghost"
              size="icon-sm"
              aria-label="Refresh Git Center"
              onClick={center.refresh}
            >
              <IconRefresh className={cn("size-3.5", center.refreshing && "animate-spin")} />
            </Button>
          </ActionTooltip>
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
            <ResizableHandle className={HANDLE_CLASS} />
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
            setView("pulls");
            setInspector({ kind: "pr", number: created.number });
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
