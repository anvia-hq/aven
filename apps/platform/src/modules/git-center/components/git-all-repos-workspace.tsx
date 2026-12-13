import { IconGitFork, IconRefresh } from "@tabler/icons-react";
import { useNavigate } from "@tanstack/react-router";
import { cn } from "cn";
import { useEffect, useState } from "react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Button } from "@aven/ui/button";
import {
  ResizableHandle,
  ResizablePanel,
  ResizablePanelGroup,
  useDefaultLayout,
} from "@aven/ui/resizable";
import { Skeleton } from "@aven/ui/skeleton";
import { safeStorage } from "@aven/ui/use-local-storage";
import { useMediaQuery } from "@aven/ui/use-media-query";

import { useGitPullRequest } from "../hooks/use-git-pull-request";
import { useGitQueue } from "../hooks/use-git-queue";
import { GitPrInspector } from "./git-pr-inspector";
import { GitPullQueue } from "./git-pull-queue";

const HANDLE_CLASS =
  "w-px bg-border/70 transition-colors hover:bg-primary/50 data-[resize-handle-active]:bg-primary/70 after:w-2.5";

export function GitAllReposWorkspace() {
  const navigate = useNavigate();
  const wide = useMediaQuery("(min-width: 1024px)");
  const {
    queue,
    loading,
    refreshing,
    error,
    busyKey,
    refresh,
    quickMerge,
    quickUpdateBranch,
    handoff,
  } = useGitQueue();

  const [selected, setSelected] = useState<{ projectId: string; number: number } | null>(null);

  const pr = useGitPullRequest(selected?.projectId ?? null, selected?.number ?? null, refresh);

  const layout = useDefaultLayout({
    id: "aven.git-center.all-repos",
    panelIds: ["queue", "inspector"],
    storage: safeStorage,
  });

  useEffect(() => {
    const pulls = queue?.pulls ?? [];

    if (pulls.length === 0) {
      setSelected(null);
      return;
    }

    setSelected((current) => {
      if (
        current &&
        pulls.some((p) => p.projectId === current.projectId && p.number === current.number)
      ) {
        return current;
      }

      return { projectId: pulls[0]!.projectId, number: pulls[0]!.number };
    });
  }, [queue]);

  if (loading && !queue) {
    return (
      <div className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] min-w-0 flex-col overflow-hidden bg-background md:h-(--app-height)">
        <div className="flex h-11 shrink-0 items-center gap-3 border-b border-border/70 px-3">
          <Skeleton className="h-5 w-40" />
        </div>
        <div className="flex min-h-0 flex-1 gap-4 p-4">
          <Skeleton className="h-full w-1/2" />
          <Skeleton className="h-full w-1/2" />
        </div>
      </div>
    );
  }

  if (!queue) {
    return (
      <div className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] items-center justify-center p-6 text-sm text-muted-foreground md:h-(--app-height)">
        {error ?? "Could not load pull request queue."}
      </div>
    );
  }

  if (queue.projectCount === 0) {
    return (
      <main className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] flex-col items-center justify-center gap-3 bg-background p-6 text-center md:h-(--app-height)">
        <IconGitFork className="size-10 text-muted-foreground/50" />
        <h1 className="text-lg font-semibold">Git Center</h1>
        <p className="max-w-sm text-sm text-muted-foreground">
          Add a GitHub repository or local folder in Projects to review, fix CI, and merge pull
          requests here.
        </p>
        <Button onClick={() => void navigate({ to: "/projects" })}>Go to Projects</Button>
      </main>
    );
  }

  const selectedKey = selected ? `${selected.projectId}#${selected.number}` : null;

  const queuePane = (
    <GitPullQueue
      pulls={queue.pulls}
      selectedKey={selectedKey}
      showProject
      githubConnected={queue.githubConnected}
      busyKey={busyKey}
      emptyTitle="All repositories are clear"
      emptyDescription="No open pull requests across your connected GitHub repositories. Pick a repository on the left to inspect local workspaces or history."
      onSelect={(pull) => setSelected({ projectId: pull.projectId, number: pull.number })}
      onMerge={(pull) => void quickMerge(pull)}
      onUpdateBranch={(pull) => void quickUpdateBranch(pull)}
      onFixCi={(pull) =>
        void handoff(
          pull.projectId,
          { kind: "fix_ci", pullNumber: pull.number, branch: pull.head },
          `${pull.projectId}#${pull.number}`,
        )
      }
      onAddressReviews={(pull) =>
        void handoff(
          pull.projectId,
          { kind: "address_reviews", pullNumber: pull.number, branch: pull.head },
          `${pull.projectId}#${pull.number}`,
        )
      }
      onResolveConflicts={(pull) =>
        void handoff(
          pull.projectId,
          {
            kind: "resolve_pr_conflicts",
            pullNumber: pull.number,
            branch: pull.head,
            base: pull.base,
          },
          `${pull.projectId}#${pull.number}`,
        )
      }
    />
  );

  const inspectorPane = (
    <section className="flex h-full min-h-0 min-w-0 flex-col bg-background">
      <GitPrInspector
        key={selectedKey ?? "empty"}
        data={pr.data}
        loading={pr.loading}
        busy={pr.busy || busyKey !== null}
        logsByCheck={pr.logsByCheck}
        loadingCheckId={pr.loadingCheckId}
        onLoadCheckLogs={pr.loadCheckLogs}
        onReview={pr.review}
        onMerge={pr.merge}
        onUpdateBranch={pr.updateBranch}
        onSetState={pr.setState}
        onFixCiWithAgent={(pullNumber, branch, checkName, logSnippet) => {
          if (selected) {
            void handoff(selected.projectId, {
              kind: "fix_ci",
              pullNumber,
              branch,
              checkName,
              logSnippet,
            });
          }
        }}
        onAddressReviewsWithAgent={(pullNumber, branch) => {
          if (selected) {
            void handoff(selected.projectId, { kind: "address_reviews", pullNumber, branch });
          }
        }}
        onResolveConflictsWithAgent={(pullNumber, branch, base) => {
          if (selected) {
            void handoff(selected.projectId, {
              kind: "resolve_pr_conflicts",
              pullNumber,
              branch,
              base,
            });
          }
        }}
      />
    </section>
  );

  return (
    <div className="flex h-[calc(var(--app-height)-var(--mobile-chrome))] min-w-0 flex-col overflow-hidden bg-background md:h-(--app-height)">
      <header className="flex h-11 shrink-0 items-center justify-between gap-2 border-b border-border/70 bg-background px-3">
        <div className="flex items-baseline gap-2">
          <h1 className="text-sm font-semibold text-foreground">Ship Queue</h1>
          <span className="font-mono text-xs text-muted-foreground tabular-nums">
            {queue.pulls.length} open
          </span>
        </div>

        <ActionTooltip label="Refresh Ship Queue">
          <Button variant="ghost" size="icon-sm" aria-label="Refresh Ship Queue" onClick={refresh}>
            <IconRefresh className={cn("size-3.5", refreshing && "animate-spin")} />
          </Button>
        </ActionTooltip>
      </header>

      <div className="flex min-h-0 flex-1 overflow-hidden">
        {wide ? (
          <ResizablePanelGroup
            orientation="horizontal"
            defaultLayout={layout.defaultLayout}
            onLayoutChanged={layout.onLayoutChanged}
          >
            <ResizablePanel id="queue" defaultSize="46" minSize="30" maxSize="65">
              {queuePane}
            </ResizablePanel>
            <ResizableHandle className={HANDLE_CLASS} />
            <ResizablePanel id="inspector" defaultSize="54" minSize="35">
              {inspectorPane}
            </ResizablePanel>
          </ResizablePanelGroup>
        ) : (
          <div className="flex min-h-0 flex-1 flex-col overflow-hidden">
            <div className="min-h-0 flex-1 overflow-hidden">{queuePane}</div>
            <div className="h-[48%] shrink-0 overflow-hidden border-t border-border/70">
              {inspectorPane}
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
