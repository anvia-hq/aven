import {
  IconAlertTriangle,
  IconCheck,
  IconChecklist,
  IconChevronDown,
  IconCircleCheck,
  IconCircleX,
  IconClock,
  IconDots,
  IconExternalLink,
  IconGitMerge,
  IconGitPullRequest,
  IconMessageCircle,
  IconRefresh,
  IconSparkles,
  IconX,
} from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { cn } from "cn";
import { Fragment, useMemo, useRef, useState, type ReactNode } from "react";

import { Button } from "@aven/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@aven/ui/dropdown-menu";
import { Skeleton } from "@aven/ui/skeleton";
import { Spinner } from "@aven/ui/spinner";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@aven/ui/tabs";
import { Textarea } from "@aven/ui/textarea";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";
import { useLocalStorage } from "@aven/ui/use-local-storage";
import { ActionTooltip } from "@/components/action-tooltip";
import { Markdown } from "@/components/markdown";
import { shortTimeAgo } from "@/lib/format";
import { DiffStat } from "@/modules/diff/components/diff-stat";

import type {
  GitCenterCheckLogResponse,
  GitCenterPullDetailResponse,
  GitPullComment,
} from "../types";
import { GitDiffViewer } from "./git-diff-viewer";

type PrInspectorTab = "comments" | "checks" | "files";

function isPrInspectorTab(value: unknown): value is PrInspectorTab {
  return value === "comments" || value === "checks" || value === "files";
}

function statusMeta(status: GitCenterPullDetailResponse["pull"]["status"]) {
  if (status === "open") return { label: "Open", dot: "bg-success", text: "text-success" };

  if (status === "merged") return { label: "Merged", dot: "bg-primary", text: "text-primary" };

  if (status === "closed") {
    return { label: "Closed", dot: "bg-destructive", text: "text-destructive" };
  }

  return { label: "Draft", dot: "bg-muted-foreground", text: "text-muted-foreground" };
}

function reviewVerdict(state: GitPullComment["reviewState"]) {
  if (state === "approved") return { label: "Approved", className: "text-success" };

  if (state === "changes_requested") {
    return { label: "Changes requested", className: "text-destructive" };
  }

  if (state === "dismissed") return { label: "Dismissed", className: "text-muted-foreground" };

  return { label: "Reviewed", className: "text-muted-foreground" };
}

const CHECK_STATE_ORDER = { failure: 0, pending: 1, success: 2 } as const;

const UNDERLINE_TAB_CLASS =
  "relative h-9 flex-none rounded-none border-0 px-0 text-xs font-medium text-muted-foreground after:pointer-events-none after:absolute after:inset-x-0 after:-bottom-px after:h-0.5 after:rounded-t after:bg-transparent data-active:bg-transparent data-active:text-foreground data-active:after:bg-foreground dark:data-active:bg-transparent";

type Props = {
  data: GitCenterPullDetailResponse | null;
  loading: boolean;
  busy: boolean;
  logsByCheck: Record<number, GitCenterCheckLogResponse>;
  loadingCheckId: number | null;
  onLoadCheckLogs: (checkRunId: number) => Promise<GitCenterCheckLogResponse | null>;
  onReview: (event: "APPROVE" | "REQUEST_CHANGES" | "COMMENT", body: string) => Promise<boolean>;
  onMerge: (method: "merge" | "squash" | "rebase" | "enqueue") => Promise<boolean>;
  onUpdateBranch: () => Promise<boolean>;
  onSetState: (state: "open" | "closed") => Promise<boolean>;
  onFixCiWithAgent: (
    pullNumber: number,
    branch: string,
    checkName?: string,
    logSnippet?: string,
  ) => void;
  onAddressReviewsWithAgent: (pullNumber: number, branch: string) => void;
  onResolveConflictsWithAgent: (pullNumber: number, branch: string, base: string) => void;
};

export function GitPrInspector({
  data,
  loading,
  busy,
  logsByCheck,
  loadingCheckId,
  onLoadCheckLogs,
  onReview,
  onMerge,
  onUpdateBranch,
  onSetState,
  onFixCiWithAgent,
  onAddressReviewsWithAgent,
  onResolveConflictsWithAgent,
}: Props) {
  const [storedTab, setTab] = useLocalStorage<PrInspectorTab>("aven.git-center.pr-tab", "comments");
  const tab: PrInspectorTab = isPrInspectorTab(storedTab) ? storedTab : "comments";
  const [reviewBody, setReviewBody] = useState("");
  const [expandedCheck, setExpandedCheck] = useState<number | null>(null);
  const reviewInputRef = useRef<HTMLTextAreaElement | null>(null);

  const patch = useMemo(() => {
    if (!data) return "";

    return data.pull.files
      .flatMap((file) => {
        if (!file.patch) return [];

        const from = file.oldPath ?? file.path;
        return [
          `diff --git a/${from} b/${file.path}`,
          `--- a/${from}`,
          `+++ b/${file.path}`,
          file.patch,
        ];
      })
      .join("\n");
  }, [data]);

  const sortedChecks = useMemo(() => {
    if (!data) return [];

    return [...data.pull.checks.runs].sort(
      (a, b) => CHECK_STATE_ORDER[a.state] - CHECK_STATE_ORDER[b.state],
    );
  }, [data]);

  if (loading && !data) {
    return (
      <div className="flex flex-col gap-3 p-4">
        <Skeleton className="h-5 w-3/4" />
        <Skeleton className="h-4 w-2/3" />
        <Skeleton className="mt-2 h-48 w-full" />
      </div>
    );
  }

  if (!data) {
    return (
      <div className="flex flex-1 flex-col items-center justify-center gap-1.5 p-6 text-center text-xs text-muted-foreground">
        <IconGitPullRequest className="size-6 opacity-40" />
        <span>Select a pull request to inspect comments, checks, and diffs.</span>
      </div>
    );
  }

  const { pull, unresolvedComments, comments = [], githubConnected, thread } = data;
  const isOpen = pull.status === "open" || pull.status === "draft";
  const hasConflicts = pull.mergeable === false;
  const failedChecks = pull.checks.runs.filter((r) => r.state === "failure");
  const fixCiBusy = busy || loadingCheckId !== null;
  const hasDescription = pull.body.trim().length > 0;
  const commentTotal = unresolvedComments.length + comments.length;
  const status = statusMeta(pull.status);
  const hasBlockers =
    isOpen && (hasConflicts || failedChecks.length > 0 || unresolvedComments.length > 0);

  const focusReviewComposer = () => {
    setTab("comments");
    window.requestAnimationFrame(() => {
      reviewInputRef.current?.scrollIntoView({ behavior: "smooth", block: "nearest" });
      reviewInputRef.current?.focus();
    });
  };

  const dispatchFixCi = async (check?: (typeof failedChecks)[number]) => {
    const checkId = check?.id;
    const existing = checkId ? logsByCheck[checkId] : undefined;
    let fetched = existing;

    if (checkId && !existing) {
      const loaded = await onLoadCheckLogs(checkId);

      if (!loaded) return;

      fetched = loaded;
    }

    const rawSnippet = fetched?.logs ?? fetched?.text ?? check?.summary ?? undefined;
    const logSnippet =
      rawSnippet && rawSnippet.length > 12_000 ? rawSnippet.slice(-12_000) : rawSnippet;
    onFixCiWithAgent(pull.number, pull.head, check?.name, logSnippet);
  };

  const checksDotClass = () => {
    if (pull.checks.state === "failure") return "bg-destructive";

    if (pull.checks.state === "pending") return "bg-info";

    if (pull.checks.state === "success") return "bg-success";

    return null;
  };

  const metaParts: { id: string; node: ReactNode }[] = [
    {
      id: "status",
      node: (
        <span className={cn("inline-flex items-center gap-1.5 font-medium", status.text)}>
          <span className={cn("size-1.5 shrink-0 rounded-full", status.dot)} />
          <span>{status.label}</span>
        </span>
      ),
    },
    {
      id: "num",
      node: <span className="font-mono tabular-nums">#{pull.number}</span>,
    },
    {
      id: "branches",
      node: (
        <span className="inline-flex max-w-64 items-center gap-1 font-mono">
          <span className="truncate">{pull.head}</span>
          <span className="shrink-0 opacity-60">→</span>
          <span className="shrink-0">{pull.base}</span>
        </span>
      ),
    },
    {
      id: "diff",
      node: (
        <span className="font-mono">
          <DiffStat additions={pull.additions} deletions={pull.deletions} />
        </span>
      ),
    },
    {
      id: "age",
      node: (
        <span className="font-mono opacity-80 tabular-nums">{shortTimeAgo(pull.updatedAt)}</span>
      ),
    },
  ];

  if (thread) {
    metaParts.push({
      id: "thread",
      node: (
        <Link
          to="/threads/$threadId"
          params={{ threadId: thread.id }}
          className="inline-flex max-w-48 items-center gap-1 text-muted-foreground transition-colors hover:text-foreground hover:underline"
          title={`Open thread: ${thread.title}`}
        >
          {thread.running ? (
            <Spinner className="size-2.5 shrink-0" />
          ) : (
            <IconMessageCircle className="size-3 shrink-0" />
          )}
          <span className="truncate">{thread.title}</span>
        </Link>
      ),
    });
  }

  const dotClass = checksDotClass();

  return (
    <div className="flex min-h-0 flex-1 flex-col bg-background">
      <div className="flex shrink-0 flex-col gap-2 px-4 pt-3.5 pb-2.5">
        <div className="flex items-start justify-between gap-3">
          <h3 className="min-w-0 flex-1 text-[0.9375rem] leading-snug font-semibold text-foreground">
            {pull.title}
          </h3>

          <div className="flex shrink-0 items-center gap-1">
            {isOpen && githubConnected && (
              <DropdownMenu>
                <DropdownMenuTrigger
                  render={
                    <Button
                      size="xs"
                      variant={hasConflicts || failedChecks.length > 0 ? "outline" : "default"}
                      disabled={busy}
                    />
                  }
                >
                  <IconGitMerge className="size-3.5" />
                  <span>Merge</span>
                  <IconChevronDown className="size-3 opacity-70" />
                </DropdownMenuTrigger>
                <DropdownMenuContent align="end" className="w-auto min-w-48 whitespace-nowrap">
                  <DropdownMenuItem onClick={() => void onMerge("squash")}>
                    Squash and merge
                  </DropdownMenuItem>
                  <DropdownMenuItem onClick={() => void onMerge("merge")}>
                    Create a merge commit
                  </DropdownMenuItem>
                  <DropdownMenuItem onClick={() => void onMerge("rebase")}>
                    Rebase and merge
                  </DropdownMenuItem>
                  <DropdownMenuItem onClick={() => void onMerge("enqueue")}>
                    Add to merge queue
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            )}

            {isOpen && !githubConnected && (
              <Link
                to="/settings/workspace"
                className="inline-flex h-6 items-center rounded-md border border-border px-2 text-[0.6875rem] text-muted-foreground transition-colors hover:text-foreground"
              >
                Connect GitHub
              </Link>
            )}

            {pull.status === "closed" && githubConnected && (
              <Button
                variant="outline"
                size="xs"
                disabled={busy}
                onClick={() => void onSetState("open")}
              >
                Reopen
              </Button>
            )}

            {isOpen && githubConnected ? (
              <DropdownMenu>
                <Tooltip>
                  <TooltipTrigger
                    render={
                      <DropdownMenuTrigger
                        render={
                          <Button
                            variant="ghost"
                            size="icon-xs"
                            aria-label="More pull request actions"
                            disabled={busy}
                          />
                        }
                      />
                    }
                  >
                    <IconDots className="size-4" />
                  </TooltipTrigger>
                  <TooltipContent>More pull request actions</TooltipContent>
                </Tooltip>
                <DropdownMenuContent align="end" className="w-auto min-w-44 whitespace-nowrap">
                  <DropdownMenuItem onClick={() => void onUpdateBranch()}>
                    <IconRefresh className="size-3.5" />
                    <span>Update branch</span>
                  </DropdownMenuItem>
                  <DropdownMenuItem
                    render={<a href={pull.url} target="_blank" rel="noreferrer noopener" />}
                  >
                    <IconExternalLink className="size-3.5" />
                    <span>Open on GitHub</span>
                  </DropdownMenuItem>
                  <DropdownMenuSeparator />
                  <DropdownMenuItem variant="destructive" onClick={() => void onSetState("closed")}>
                    <IconX className="size-3.5" />
                    <span>Close pull request</span>
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            ) : (
              <ActionTooltip label="Open PR on GitHub">
                <a
                  href={pull.url}
                  target="_blank"
                  rel="noreferrer noopener"
                  aria-label="Open PR on GitHub"
                  className="inline-flex size-6 shrink-0 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-accent hover:text-foreground"
                >
                  <IconExternalLink className="size-3.5" />
                </a>
              </ActionTooltip>
            )}
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-x-1.5 gap-y-1 text-[0.6875rem] text-muted-foreground">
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

        {hasBlockers && (
          <div className="flex flex-wrap items-center gap-1.5 pt-0.5">
            {hasConflicts && (
              <Button
                size="xs"
                variant="destructive"
                disabled={busy}
                onClick={() => onResolveConflictsWithAgent(pull.number, pull.head, pull.base)}
              >
                <IconAlertTriangle className="size-3.5" />
                <span>Resolve conflicts</span>
              </Button>
            )}

            {failedChecks.length > 0 && (
              <Button
                size="xs"
                variant="outline"
                disabled={fixCiBusy}
                onClick={() => void dispatchFixCi(failedChecks[0])}
              >
                <IconSparkles className="size-3.5" />
                <span>Fix CI</span>
              </Button>
            )}

            {unresolvedComments.length > 0 && (
              <Button
                size="xs"
                variant="outline"
                disabled={busy}
                onClick={() => onAddressReviewsWithAgent(pull.number, pull.head)}
              >
                <IconSparkles className="size-3.5" />
                <span>Address {unresolvedComments.length} comment(s)</span>
              </Button>
            )}
          </div>
        )}
      </div>

      <Tabs
        value={tab}
        onValueChange={(next) => {
          if (isPrInspectorTab(next)) setTab(next);
        }}
        className="flex min-h-0 flex-1 flex-col gap-0"
      >
        <div className="flex shrink-0 items-center justify-between border-b border-border/70 px-4">
          <TabsList variant="line" aria-label="Pull request details" className="h-9 gap-4 p-0">
            <TabsTrigger value="comments" className={UNDERLINE_TAB_CLASS}>
              <span>Comments</span>
              {commentTotal > 0 && (
                <span className="font-mono text-[0.6875rem] text-muted-foreground tabular-nums">
                  {commentTotal}
                </span>
              )}
            </TabsTrigger>
            <TabsTrigger value="checks" className={UNDERLINE_TAB_CLASS}>
              {dotClass && <span className={cn("size-1.5 shrink-0 rounded-full", dotClass)} />}
              <span>Checks</span>
              {pull.checks.runs.length > 0 && (
                <span className="font-mono text-[0.6875rem] text-muted-foreground tabular-nums">
                  {pull.checks.runs.length}
                </span>
              )}
            </TabsTrigger>
            <TabsTrigger value="files" className={UNDERLINE_TAB_CLASS}>
              <span>Files</span>
              <span className="font-mono text-[0.6875rem] text-muted-foreground tabular-nums">
                {pull.changedFiles}
              </span>
            </TabsTrigger>
          </TabsList>

          {isOpen && githubConnected && (
            <Button
              variant="ghost"
              size="xs"
              className="h-6 gap-1 px-2 text-[0.6875rem] text-muted-foreground hover:text-foreground"
              disabled={busy}
              onClick={focusReviewComposer}
            >
              <IconCheck className="size-3" />
              <span>Review</span>
            </Button>
          )}
        </div>

        <TabsContent value="comments" className="min-h-0 flex-1 overflow-y-auto px-4 py-3 text-xs">
          <div className="flex flex-col">
            {hasDescription && (
              <div className="border-b border-border/60 pb-3.5">
                <div className="mb-1.5 flex items-center justify-between gap-2 text-xs">
                  <div className="flex min-w-0 items-center gap-1.5">
                    <span className="truncate font-medium text-foreground">
                      {pull.author ?? "Author"}
                    </span>
                    <span className="text-[0.6875rem] text-muted-foreground">opened PR</span>
                  </div>
                  <span className="shrink-0 font-mono text-[0.6875rem] text-muted-foreground tabular-nums">
                    {shortTimeAgo(pull.createdAt)}
                  </span>
                </div>
                <div className="[&_div.prose]:text-xs [&_div.prose]:leading-5">
                  <Markdown>{pull.body}</Markdown>
                </div>
              </div>
            )}

            {unresolvedComments.length > 0 && (
              <div className="my-3 rounded-r-md border-l-2 border-info bg-info/5 px-3 py-2.5">
                <div className="mb-2 flex items-center justify-between gap-2">
                  <span className="text-[0.6875rem] font-medium text-info tabular-nums">
                    Unresolved review threads ({unresolvedComments.length})
                  </span>
                  <Button
                    variant="outline"
                    size="xs"
                    className="h-5 gap-1 px-1.5 text-[0.625rem]"
                    disabled={busy}
                    onClick={() => onAddressReviewsWithAgent(pull.number, pull.head)}
                  >
                    <IconSparkles className="size-3" />
                    <span>Address all</span>
                  </Button>
                </div>
                <div className="flex flex-col divide-y divide-border/50">
                  {unresolvedComments.map((comment, idx) => (
                    <div
                      key={`${comment.path}-${idx}`}
                      className={idx === 0 ? "pb-2" : "py-2 last:pb-0"}
                    >
                      <div className="flex items-center gap-1.5 font-mono text-[0.6875rem] text-muted-foreground">
                        <span className="truncate font-medium text-foreground">{comment.path}</span>
                        {comment.author && <span>· {comment.author}</span>}
                        {comment.outdated && (
                          <span className="text-[0.625rem] opacity-75">· outdated</span>
                        )}
                      </div>
                      <div className="mt-1 [&_div.prose]:text-xs [&_div.prose]:leading-5">
                        <Markdown>{comment.text}</Markdown>
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            )}

            {comments.length > 0 && (
              <div className="divide-y divide-border/60">
                {comments.map((comment) => {
                  const verdict =
                    comment.kind === "review" ? reviewVerdict(comment.reviewState) : null;
                  return (
                    <div key={comment.id} className="py-3.5 first:pt-3">
                      <div className="mb-1.5 flex items-center justify-between gap-2 text-xs">
                        <div className="flex min-w-0 items-center gap-1.5">
                          <span className="truncate font-medium text-foreground">
                            {comment.author ?? "Unknown"}
                          </span>
                          {verdict && (
                            <span className={cn("text-[0.6875rem]", verdict.className)}>
                              · {verdict.label}
                            </span>
                          )}
                        </div>
                        <div className="flex shrink-0 items-center gap-1.5 text-muted-foreground">
                          <span className="font-mono text-[0.6875rem] tabular-nums">
                            {shortTimeAgo(comment.createdAt)}
                          </span>
                          {comment.url && (
                            <ActionTooltip label="Open comment on GitHub">
                              <a
                                href={comment.url}
                                target="_blank"
                                rel="noreferrer noopener"
                                aria-label="Open comment on GitHub"
                                className="rounded p-0.5 transition-colors hover:bg-accent hover:text-foreground"
                              >
                                <IconExternalLink className="size-3" />
                              </a>
                            </ActionTooltip>
                          )}
                        </div>
                      </div>
                      <div className="[&_div.prose]:text-xs [&_div.prose]:leading-5">
                        <Markdown>{comment.body}</Markdown>
                      </div>
                    </div>
                  );
                })}
              </div>
            )}

            {!hasDescription && unresolvedComments.length === 0 && comments.length === 0 && (
              <div className="flex flex-col items-center justify-center gap-1.5 py-12 text-center text-muted-foreground">
                <IconMessageCircle className="size-5 opacity-40" />
                <span>No comments yet.</span>
              </div>
            )}

            {isOpen && githubConnected && (
              <div className="mt-4 overflow-hidden rounded-xl border border-border/70 bg-(--chrome) transition-[border-color,box-shadow] focus-within:border-ring focus-within:ring-2 focus-within:ring-ring/15">
                <Textarea
                  ref={reviewInputRef}
                  value={reviewBody}
                  onChange={(e) => setReviewBody(e.target.value)}
                  placeholder="Leave a review or comment…"
                  rows={3}
                  className="min-h-20 resize-none rounded-none border-0 bg-transparent px-3.5 py-3 text-xs leading-5 shadow-none placeholder:text-muted-foreground/65 focus-visible:border-transparent focus-visible:ring-0! dark:bg-transparent"
                />
                <div className="flex flex-wrap items-center justify-between gap-2 border-t border-border/60 px-2.5 py-2">
                  <Button
                    size="xs"
                    variant="ghost"
                    className="text-muted-foreground hover:text-destructive"
                    disabled={busy || !reviewBody.trim()}
                    onClick={async () => {
                      if (await onReview("REQUEST_CHANGES", reviewBody)) setReviewBody("");
                    }}
                  >
                    Request changes
                  </Button>
                  <div className="ml-auto flex items-center gap-1.5">
                    <Button
                      size="xs"
                      variant="outline"
                      disabled={busy || !reviewBody.trim()}
                      onClick={async () => {
                        if (await onReview("COMMENT", reviewBody)) setReviewBody("");
                      }}
                    >
                      Comment
                    </Button>
                    <Button
                      size="xs"
                      variant="default"
                      disabled={busy}
                      onClick={async () => {
                        if (await onReview("APPROVE", reviewBody)) setReviewBody("");
                      }}
                    >
                      <IconCheck className="size-3.5" />
                      <span>Approve</span>
                    </Button>
                  </div>
                </div>
              </div>
            )}
          </div>
        </TabsContent>

        <TabsContent value="checks" className="min-h-0 flex-1 overflow-y-auto px-4 py-2 text-xs">
          {sortedChecks.length === 0 ? (
            <div className="flex flex-col items-center justify-center gap-1.5 py-12 text-center text-muted-foreground">
              <IconChecklist className="size-5 opacity-40" />
              <span>No CI checks reported for this pull request.</span>
            </div>
          ) : (
            <div className="divide-y divide-border/50">
              {sortedChecks.map((run, idx) => {
                const checkId = run.id;
                const logData = checkId ? logsByCheck[checkId] : undefined;
                const isExpanded = checkId !== undefined && expandedCheck === checkId;
                return (
                  <div key={`${run.name}-${idx}`} className="py-2">
                    <div className="flex items-center gap-2">
                      {run.state === "success" && (
                        <IconCircleCheck className="size-3.5 shrink-0 text-success" />
                      )}
                      {run.state === "failure" && (
                        <IconCircleX className="size-3.5 shrink-0 text-destructive" />
                      )}
                      {run.state === "pending" && (
                        <IconClock className="size-3.5 shrink-0 text-info" />
                      )}
                      <span className="min-w-0 flex-1 truncate text-foreground">{run.name}</span>
                      {checkId && (
                        <Button
                          variant="ghost"
                          size="xs"
                          className="h-5 px-1.5 text-[0.6875rem] text-muted-foreground"
                          disabled={loadingCheckId === checkId}
                          onClick={async () => {
                            if (isExpanded) {
                              setExpandedCheck(null);
                              return;
                            }

                            setExpandedCheck(checkId);

                            if (!logData) await onLoadCheckLogs(checkId);
                          }}
                        >
                          {loadingCheckId === checkId && "Loading…"}
                          {loadingCheckId !== checkId && (isExpanded ? "Hide logs" : "Logs")}
                        </Button>
                      )}
                      {run.state === "failure" && (
                        <Button
                          variant="outline"
                          size="xs"
                          className="h-5 gap-1 px-1.5 text-[0.6875rem]"
                          disabled={fixCiBusy}
                          onClick={() => void dispatchFixCi(run)}
                        >
                          <IconSparkles className="size-3" />
                          <span>Fix CI</span>
                        </Button>
                      )}
                    </div>
                    {isExpanded && logData && (
                      <div className="mt-2 pl-5">
                        {logData.scopeRequired ? (
                          <div className="text-[0.6875rem] text-muted-foreground">
                            Reconnect GitHub in{" "}
                            <Link to="/settings/workspace" className="underline">
                              Settings &gt; Overview
                            </Link>{" "}
                            with Actions read permission to inspect job logs.
                          </div>
                        ) : (
                          <pre className="max-h-72 overflow-auto rounded-md bg-muted/60 p-2.5 font-mono text-[0.6875rem] whitespace-pre-wrap">
                            {logData.logs ||
                              logData.text ||
                              logData.summary ||
                              "No log output available."}
                          </pre>
                        )}
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}
        </TabsContent>

        <TabsContent value="files" className="flex min-h-0 flex-1 flex-col">
          <GitDiffViewer
            patch={patch}
            truncated={pull.filesTruncated}
            emptyMessage="No file patches returned for this PR."
            resetKey={`pr-${pull.number}`}
          />
        </TabsContent>
      </Tabs>
    </div>
  );
}
