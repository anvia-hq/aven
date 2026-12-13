import {
  IconCircleCheck,
  IconCircleX,
  IconClock,
  IconGitMerge,
  IconGitPullRequest,
  IconGitPullRequestDraft,
  IconMessageCircle,
  IconRefresh,
  IconSearch,
  IconSparkles,
  IconX,
} from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { cn } from "cn";
import { Fragment, useMemo, useState, type KeyboardEvent, type ReactNode } from "react";

import { Button } from "@aven/ui/button";
import { Input } from "@aven/ui/input";
import { Spinner } from "@aven/ui/spinner";
import { useLocalStorage } from "@aven/ui/use-local-storage";
import { shortTimeAgo } from "@/lib/format";
import { DiffStat } from "@/modules/diff/components/diff-stat";

import { classifyPull } from "../graph-rows";
import type { GitCenterPullItem, PullPrimaryAction, PullTriageBucket } from "../types";

type FilterBucket = "all" | PullTriageBucket;

type Props = {
  pulls: GitCenterPullItem[];
  selectedKey: string | null;
  showProject?: boolean;
  githubConnected: boolean;
  busyKey: string | null;
  emptyTitle?: string;
  emptyDescription?: string;
  onSelect: (pull: GitCenterPullItem) => void;
  onMerge: (pull: GitCenterPullItem) => void;
  onUpdateBranch: (pull: GitCenterPullItem) => void;
  onFixCi: (pull: GitCenterPullItem) => void;
  onAddressReviews: (pull: GitCenterPullItem) => void;
  onResolveConflicts: (pull: GitCenterPullItem) => void;
};

const BUCKET_META: { id: PullTriageBucket; label: string }[] = [
  { id: "ready", label: "Ready to Merge" },
  { id: "attention", label: "Needs Attention" },
  { id: "running", label: "In Progress" },
  { id: "draft", label: "Drafts" },
];

function handleRowKeyDown(event: KeyboardEvent<HTMLDivElement>, activate: () => void) {
  if (event.target !== event.currentTarget) return;

  if (event.key === "Enter" || event.key === " ") {
    event.preventDefault();
    activate();
  }
}

function actionLabel(action: PullPrimaryAction) {
  if (action === "merge") return "Merge";

  if (action === "fix_ci") return "Fix CI";

  if (action === "resolve_conflicts") return "Resolve";

  if (action === "address_reviews") return "Address";

  if (action === "update_branch") return "Update";

  return null;
}

function ActionIcon({ action, spinning }: { action: PullPrimaryAction; spinning: boolean }) {
  if (spinning) return <Spinner className="size-3" />;

  if (action === "merge") return <IconGitMerge className="size-3" />;

  if (action === "update_branch") return <IconRefresh className="size-3" />;

  return <IconSparkles className="size-3" />;
}

function PullStatusIcon({ pull, bucket }: { pull: GitCenterPullItem; bucket: PullTriageBucket }) {
  if (pull.thread?.running) return <Spinner className="size-4 text-info" />;

  if (pull.checksState === "failure" || pull.mergeState === "conflicting") {
    return <IconCircleX className="size-4 text-destructive" />;
  }

  if (pull.reviewDecision === "changes_requested" || pull.unresolvedThreads > 0) {
    return <IconMessageCircle className="size-4 text-info" />;
  }

  if (pull.checksState === "pending") return <IconClock className="size-4 text-info" />;

  if (pull.status === "draft") {
    return <IconGitPullRequestDraft className="size-4 text-muted-foreground" />;
  }

  if (bucket === "ready" || pull.checksState === "success") {
    return <IconCircleCheck className="size-4 text-success" />;
  }

  return <IconGitPullRequest className="size-4 text-muted-foreground" />;
}

function statusSignalOf(pull: GitCenterPullItem): { label: string; className: string } | null {
  if (pull.mergeState === "conflicting") {
    return { label: "Conflicts", className: "text-destructive" };
  }

  if (pull.checksState === "failure") {
    return { label: "CI failed", className: "text-destructive" };
  }

  if (pull.reviewDecision === "changes_requested") {
    return { label: "Changes requested", className: "text-destructive" };
  }

  if (pull.unresolvedThreads > 0) {
    const noun = pull.unresolvedThreads === 1 ? "unresolved comment" : "unresolved comments";
    return { label: `${pull.unresolvedThreads} ${noun}`, className: "text-info tabular-nums" };
  }

  if (pull.mergeState === "behind") {
    return { label: `Behind ${pull.base}`, className: "text-muted-foreground" };
  }

  if (pull.reviewDecision === "approved") {
    return { label: "Approved", className: "text-success" };
  }

  return null;
}

export function GitPullQueue({
  pulls,
  selectedKey,
  showProject = false,
  githubConnected,
  busyKey,
  emptyTitle = "No open pull requests",
  emptyDescription = "Open a pull request from a thread or click New PR to start shipping.",
  onSelect,
  onMerge,
  onUpdateBranch,
  onFixCi,
  onAddressReviews,
  onResolveConflicts,
}: Props) {
  const [query, setQuery] = useState("");
  const [storedBucket, setBucketFilter] = useLocalStorage<FilterBucket>(
    "aven.git-center.pull-bucket",
    "all",
  );

  const classified = useMemo(
    () =>
      pulls.map((pull) => ({
        pull,
        ...classifyPull(pull),
      })),
    [pulls],
  );

  const counts = useMemo(() => {
    const map: Record<PullTriageBucket, number> = {
      ready: 0,
      attention: 0,
      running: 0,
      draft: 0,
    };

    for (const item of classified) map[item.bucket] += 1;

    return map;
  }, [classified]);

  const validBucket: FilterBucket =
    storedBucket === "all" ||
    storedBucket === "ready" ||
    storedBucket === "attention" ||
    storedBucket === "running" ||
    storedBucket === "draft"
      ? storedBucket
      : "all";
  const bucketFilter: FilterBucket =
    validBucket !== "all" && counts[validBucket] === 0 ? "all" : validBucket;

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return classified.filter(({ pull, bucket }) => {
      if (bucketFilter !== "all" && bucket !== bucketFilter) return false;

      if (!q) return true;

      return (
        pull.title.toLowerCase().includes(q) ||
        String(pull.number).includes(q) ||
        pull.head.toLowerCase().includes(q) ||
        pull.projectName.toLowerCase().includes(q) ||
        (pull.author ?? "").toLowerCase().includes(q)
      );
    });
  }, [bucketFilter, classified, query]);

  const grouped = useMemo(() => {
    const byBucket: Record<PullTriageBucket, typeof filtered> = {
      ready: [],
      attention: [],
      running: [],
      draft: [],
    };

    for (const item of filtered) byBucket[item.bucket].push(item);

    return BUCKET_META.flatMap((meta) =>
      byBucket[meta.id].length > 0 ? [{ ...meta, items: byBucket[meta.id] }] : [],
    );
  }, [filtered]);

  const runAction = (pull: GitCenterPullItem, action: PullPrimaryAction) => {
    if (action === "merge") onMerge(pull);
    else if (action === "fix_ci") onFixCi(pull);
    else if (action === "resolve_conflicts") onResolveConflicts(pull);
    else if (action === "address_reviews") onAddressReviews(pull);
    else if (action === "update_branch") onUpdateBranch(pull);
  };

  return (
    <div className="flex h-full min-h-0 flex-col bg-background">
      {pulls.length > 0 && (
        <div className="flex shrink-0 flex-col gap-1.5 border-b border-border/60 bg-muted/15 px-3 py-2">
          <div className="relative">
            <IconSearch className="pointer-events-none absolute top-1/2 left-2.5 size-3.5 -translate-y-1/2 text-muted-foreground" />
            <Input
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={showProject ? "Filter PRs across repos…" : "Filter pull requests…"}
              className="h-7 pr-7 pl-7.5 text-xs"
            />
            {query && (
              <Button
                variant="ghost"
                size="icon-xs"
                aria-label="Clear PR filter"
                className="absolute top-1/2 right-1 size-5 -translate-y-1/2 text-muted-foreground"
                onClick={() => setQuery("")}
              >
                <IconX className="size-3" />
              </Button>
            )}
          </div>

          <div className="flex flex-wrap items-center gap-1">
            {(
              [
                { id: "all", label: "All", count: pulls.length },
                { id: "ready", label: "Ready", count: counts.ready },
                { id: "attention", label: "Attention", count: counts.attention },
                { id: "running", label: "In Progress", count: counts.running },
                { id: "draft", label: "Draft", count: counts.draft },
              ] as const
            ).map((pill) => {
              if (pill.id !== "all" && pill.count === 0) return null;

              const active = bucketFilter === pill.id;
              return (
                <Button
                  key={pill.id}
                  variant={active ? "secondary" : "ghost"}
                  size="xs"
                  className={cn(
                    "h-6 gap-1 px-2 text-[0.6875rem] font-normal",
                    active ? "font-medium text-foreground" : "text-muted-foreground",
                  )}
                  onClick={() => setBucketFilter(pill.id)}
                >
                  <span>{pill.label}</span>
                  <span className="font-mono text-[0.625rem] opacity-75 tabular-nums">
                    {pill.count}
                  </span>
                </Button>
              );
            })}
          </div>
        </div>
      )}

      <div className="min-h-0 flex-1 overflow-y-auto">
        {pulls.length === 0 && (
          <div className="flex h-full flex-col items-center justify-center gap-1.5 p-6 text-center">
            <IconGitPullRequest className="size-7 text-muted-foreground/40" />
            <div className="text-xs font-medium text-foreground">{emptyTitle}</div>
            <p className="max-w-xs text-xs text-muted-foreground">{emptyDescription}</p>
          </div>
        )}
        {pulls.length > 0 && grouped.length === 0 && (
          <div className="flex h-40 items-center justify-center text-xs text-muted-foreground">
            No pull requests match the current filter.
          </div>
        )}
        {pulls.length > 0 && grouped.length > 0 && (
          <div className="flex flex-col pb-4">
            {grouped.map((group) => (
              <div key={group.id}>
                <div className="sticky top-0 z-10 flex items-center justify-between border-b border-border/50 bg-background/95 px-3 py-1.5 backdrop-blur-xs">
                  <span className="text-[0.6875rem] font-medium text-muted-foreground">
                    {group.label}
                  </span>
                  <span className="font-mono text-[0.625rem] text-muted-foreground tabular-nums">
                    {group.items.length}
                  </span>
                </div>
                <div className="divide-y divide-border/40">
                  {group.items.map(({ pull, bucket, action }) => {
                    const key = `${pull.projectId}#${pull.number}`;
                    const selected = selectedKey === key;
                    const busy = busyKey !== null;
                    const label = actionLabel(action);
                    const needsGithubWrite = action === "merge" || action === "update_branch";
                    const showAction =
                      label !== null &&
                      (!needsGithubWrite || githubConnected) &&
                      !pull.thread?.running;
                    const signal = statusSignalOf(pull);

                    const metaParts: { id: string; node: ReactNode }[] = [
                      {
                        id: "ref",
                        node: (
                          <span className="font-mono text-muted-foreground tabular-nums">
                            {showProject ? `${pull.projectName} ` : ""}#{pull.number}
                          </span>
                        ),
                      },
                    ];

                    if (signal) {
                      metaParts.push({
                        id: "signal",
                        node: <span className={signal.className}>{signal.label}</span>,
                      });
                    }

                    if (pull.additions > 0 || pull.deletions > 0) {
                      metaParts.push({
                        id: "diff",
                        node: (
                          <span className="font-mono">
                            <DiffStat additions={pull.additions} deletions={pull.deletions} />
                          </span>
                        ),
                      });
                    }

                    metaParts.push({
                      id: "age",
                      node: (
                        <span className="font-mono text-muted-foreground/80 tabular-nums">
                          {shortTimeAgo(pull.updatedAt)}
                        </span>
                      ),
                    });

                    if (pull.thread) {
                      metaParts.push({
                        id: "thread",
                        node: (
                          <Link
                            to="/threads/$threadId"
                            params={{ threadId: pull.thread.id }}
                            onClick={(e) => e.stopPropagation()}
                            className="inline-flex max-w-44 items-center gap-1 text-muted-foreground transition-colors hover:text-foreground hover:underline"
                            title={`Open thread: ${pull.thread.title}`}
                          >
                            {pull.thread.running ? (
                              <Spinner className="size-2.5 shrink-0" />
                            ) : (
                              <IconMessageCircle className="size-3 shrink-0" />
                            )}
                            <span className="truncate">{pull.thread.title}</span>
                          </Link>
                        ),
                      });
                    }

                    return (
                      <div
                        key={key}
                        role="button"
                        tabIndex={0}
                        className={cn(
                          "group flex cursor-pointer items-center gap-3 px-3 py-2.5 text-left transition-colors outline-none hover:bg-accent/40 focus-visible:ring-1 focus-visible:ring-ring focus-visible:ring-inset",
                          selected && "bg-accent/70 shadow-[inset_2px_0_0_0_var(--primary)]",
                        )}
                        onClick={() => onSelect(pull)}
                        onKeyDown={(e) => handleRowKeyDown(e, () => onSelect(pull))}
                      >
                        <div className="shrink-0">
                          <PullStatusIcon pull={pull} bucket={bucket} />
                        </div>

                        <div className="min-w-0 flex-1">
                          <div
                            className={cn(
                              "truncate text-[0.8125rem] font-medium",
                              pull.status === "draft" ? "text-muted-foreground" : "text-foreground",
                            )}
                          >
                            {pull.title}
                          </div>

                          <div className="mt-1 flex flex-wrap items-center gap-x-1.5 gap-y-0.5 text-[0.6875rem] text-muted-foreground">
                            {metaParts.map((part, index) => (
                              <Fragment key={part.id}>
                                {index > 0 && (
                                  <span aria-hidden="true" className="text-muted-foreground/45">
                                    ·
                                  </span>
                                )}
                                {part.node}
                              </Fragment>
                            ))}
                          </div>
                        </div>

                        {showAction && (
                          <Button
                            size="xs"
                            variant={action === "merge" ? "default" : "outline"}
                            disabled={busy}
                            className="shrink-0 gap-1"
                            onClick={(e) => {
                              e.stopPropagation();
                              runAction(pull, action);
                            }}
                          >
                            <ActionIcon action={action} spinning={busyKey === key} />
                            <span>{label}</span>
                          </Button>
                        )}
                      </div>
                    );
                  })}
                </div>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
