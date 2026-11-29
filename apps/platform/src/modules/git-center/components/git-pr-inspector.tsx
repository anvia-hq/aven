import {
  IconAlertTriangle,
  IconCheck,
  IconChevronDown,
  IconCircleCheck,
  IconCircleX,
  IconClock,
  IconExternalLink,
  IconGitMerge,
  IconGitPullRequest,
  IconMessageCircle,
  IconRefresh,
  IconSparkles,
} from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { useMemo, useState } from "react";

import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@aven/ui/dropdown-menu";
import { Skeleton } from "@aven/ui/skeleton";
import { Spinner } from "@aven/ui/spinner";
import { Textarea } from "@aven/ui/textarea";
import { shortTimeAgo } from "@/lib/format";
import { DiffStat } from "@/modules/diff/components/diff-stat";

import type { GitCenterCheckLogResponse, GitCenterPullDetailResponse } from "../types";
import { GitDiffViewer } from "./git-diff-viewer";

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
  const [reviewOpen, setReviewOpen] = useState(false);
  const [reviewBody, setReviewBody] = useState("");
  const [expandedCheck, setExpandedCheck] = useState<number | null>(null);
  const [commentsExpanded, setCommentsExpanded] = useState(false);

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

  if (loading && !data) {
    return (
      <div className="flex flex-col gap-3 p-4">
        <Skeleton className="h-5 w-3/4" />
        <Skeleton className="h-20 w-full" />
        <Skeleton className="h-48 w-full" />
      </div>
    );
  }

  if (!data) {
    return (
      <div className="flex flex-1 flex-col items-center justify-center gap-1.5 p-6 text-center text-xs text-muted-foreground">
        <IconGitPullRequest className="size-6 opacity-40" />
        <span>Select a pull request to inspect checks, reviews, and diffs.</span>
      </div>
    );
  }

  const { pull, unresolvedComments, githubConnected, thread } = data;
  const isOpen = pull.status === "open" || pull.status === "draft";
  const hasConflicts = pull.mergeable === false;
  const failedChecks = pull.checks.runs.filter((r) => r.state === "failure");

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex flex-col gap-2.5 border-b border-border/70 bg-muted/10 p-3 text-xs">
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-1.5">
              <IconGitPullRequest className="size-4 shrink-0 text-primary" />
              <span className="font-mono text-muted-foreground tabular-nums">#{pull.number}</span>
              <Badge variant={pull.status === "merged" ? "default" : "secondary"}>
                {pull.status}
              </Badge>
              {thread && (
                <Link
                  to="/threads/$threadId"
                  params={{ threadId: thread.id }}
                  className="inline-flex h-5 max-w-48 items-center gap-1 rounded-full bg-secondary px-2 text-[0.6875rem] text-foreground transition-colors hover:bg-accent"
                  title={`Open thread: ${thread.title}`}
                >
                  {thread.running ? (
                    <Spinner className="size-2.5 shrink-0" />
                  ) : (
                    <IconMessageCircle className="size-3 shrink-0 text-primary" />
                  )}
                  <span className="truncate">{thread.title}</span>
                </Link>
              )}
            </div>
            <h3 className="mt-1 text-sm font-semibold text-foreground">{pull.title}</h3>
          </div>
          <a
            href={pull.url}
            target="_blank"
            rel="noreferrer noopener"
            className="shrink-0 rounded-md p-1 text-muted-foreground hover:bg-accent hover:text-foreground"
            title="Open PR on GitHub"
          >
            <IconExternalLink className="size-4" />
          </a>
        </div>

        <div className="flex flex-wrap items-center gap-1.5 font-mono text-[11px] text-muted-foreground tabular-nums">
          <Badge variant="secondary" className="max-w-48 truncate font-mono text-[11px]">
            {pull.head}
          </Badge>
          <span>→</span>
          <Badge variant="secondary" className="font-mono text-[11px]">
            {pull.base}
          </Badge>
          <span>
            · <DiffStat additions={pull.additions} deletions={pull.deletions} />
          </span>
          <span>· {shortTimeAgo(pull.updatedAt)}</span>
        </div>

        {isOpen && (
          <div className="flex flex-wrap items-center gap-1.5">
            {githubConnected ? (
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
                <DropdownMenuContent align="start">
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
            ) : (
              <Link
                to="/settings/github"
                className="inline-flex h-6 items-center rounded-md border border-border bg-muted/40 px-2 text-[0.6875rem] text-muted-foreground underline hover:text-foreground"
              >
                Connect GitHub to merge
              </Link>
            )}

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
                disabled={busy}
                onClick={async () => {
                  const first = failedChecks[0];
                  const checkId = first?.id;
                  const existing = checkId ? logsByCheck[checkId] : undefined;
                  const fetched = checkId && !existing ? await onLoadCheckLogs(checkId) : existing;
                  onFixCiWithAgent(
                    pull.number,
                    pull.head,
                    first?.name,
                    fetched?.logs ?? fetched?.text ?? first?.summary ?? undefined,
                  );
                }}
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

            {githubConnected && (
              <>
                <Button
                  variant="ghost"
                  size="xs"
                  disabled={busy}
                  onClick={() => void onUpdateBranch()}
                >
                  <IconRefresh className="size-3.5" />
                  <span>Update branch</span>
                </Button>

                <Button
                  variant="ghost"
                  size="xs"
                  disabled={busy}
                  onClick={() => setReviewOpen((v) => !v)}
                >
                  <IconCheck className="size-3.5" />
                  <span>Review</span>
                </Button>

                <Button
                  variant="ghost"
                  size="xs"
                  disabled={busy}
                  className="text-muted-foreground"
                  onClick={() => void onSetState("closed")}
                >
                  Close
                </Button>
              </>
            )}
          </div>
        )}

        {githubConnected && pull.status === "closed" && (
          <div>
            <Button
              variant="outline"
              size="xs"
              disabled={busy}
              onClick={() => void onSetState("open")}
            >
              Reopen PR
            </Button>
          </div>
        )}

        {reviewOpen && githubConnected && isOpen && (
          <div className="flex flex-col gap-1.5 rounded-md border border-border bg-background p-2">
            <Textarea
              value={reviewBody}
              onChange={(e) => setReviewBody(e.target.value)}
              placeholder="Write a review comment…"
              rows={2}
              className="min-h-12 resize-none text-xs"
            />
            <div className="flex flex-wrap items-center gap-1.5">
              <Button
                size="xs"
                variant="outline"
                disabled={busy}
                onClick={async () => {
                  if (await onReview("APPROVE", reviewBody)) {
                    setReviewBody("");
                    setReviewOpen(false);
                  }
                }}
              >
                <IconCheck className="size-3.5" />
                <span>Approve</span>
              </Button>
              <Button
                size="xs"
                variant="outline"
                disabled={busy || !reviewBody.trim()}
                onClick={async () => {
                  if (await onReview("REQUEST_CHANGES", reviewBody)) {
                    setReviewBody("");
                    setReviewOpen(false);
                  }
                }}
              >
                Request changes
              </Button>
              <Button
                size="xs"
                variant="ghost"
                disabled={busy || !reviewBody.trim()}
                onClick={async () => {
                  if (await onReview("COMMENT", reviewBody)) {
                    setReviewBody("");
                    setReviewOpen(false);
                  }
                }}
              >
                Comment
              </Button>
            </div>
          </div>
        )}

        {pull.checks.runs.length > 0 && (
          <div className="overflow-hidden rounded-lg border border-border/70 bg-background">
            <div className="flex items-center justify-between border-b border-border/60 px-2.5 py-1.5 text-[11px] font-medium">
              <span className="tabular-nums">CI Checks ({pull.checks.runs.length})</span>
              <Badge
                variant={pull.checks.state === "failure" ? "destructive" : "secondary"}
                className="text-[11px]"
              >
                {pull.checks.state}
              </Badge>
            </div>
            <div className="flex max-h-36 flex-col divide-y divide-border/60 overflow-y-auto">
              {pull.checks.runs.map((run, idx) => {
                const checkId = run.id;
                const logData = checkId ? logsByCheck[checkId] : undefined;
                const isExpanded = checkId !== undefined && expandedCheck === checkId;
                return (
                  <div key={`${run.name}-${idx}`} className="px-2.5 py-1.5">
                    <div className="flex items-center gap-1.5">
                      {run.state === "success" && (
                        <IconCircleCheck className="size-3.5 shrink-0 text-success" />
                      )}
                      {run.state === "failure" && (
                        <IconCircleX className="size-3.5 shrink-0 text-destructive" />
                      )}
                      {run.state === "pending" && (
                        <IconClock className="size-3.5 shrink-0 text-info" />
                      )}
                      <span className="min-w-0 flex-1 truncate">{run.name}</span>
                      {checkId && (
                        <Button
                          variant="ghost"
                          size="xs"
                          className="h-5 px-1.5 text-[0.625rem]"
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
                          className="h-5 gap-1 px-1.5 text-[0.625rem]"
                          onClick={async () => {
                            const fetched =
                              checkId && !logData ? await onLoadCheckLogs(checkId) : logData;
                            onFixCiWithAgent(
                              pull.number,
                              pull.head,
                              run.name,
                              fetched?.logs ?? fetched?.text ?? run.summary ?? undefined,
                            );
                          }}
                        >
                          <IconSparkles className="size-3" />
                          <span>Fix CI</span>
                        </Button>
                      )}
                    </div>
                    {isExpanded && logData && (
                      <div className="mt-1.5 border-t border-border/50 pt-1.5">
                        {logData.scopeRequired ? (
                          <div className="text-[0.6875rem] text-muted-foreground">
                            Reconnect GitHub in{" "}
                            <Link to="/settings/github" className="underline">
                              Settings &gt; GitHub
                            </Link>{" "}
                            with Actions read permission to inspect job logs.
                          </div>
                        ) : (
                          <pre className="max-h-36 overflow-auto rounded bg-muted p-2 font-mono text-[0.625rem] whitespace-pre-wrap">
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
          </div>
        )}

        {unresolvedComments.length > 0 && (
          <div className="overflow-hidden rounded-lg border border-border/70 bg-background">
            <div className="flex items-center justify-between border-b border-border/60 px-2.5 py-1.5 text-[11px] font-medium">
              <Button
                variant="ghost"
                size="xs"
                className="h-auto gap-1 px-0 text-[11px] font-medium hover:bg-transparent"
                onClick={() => setCommentsExpanded((v) => !v)}
              >
                <span>Unresolved Reviews ({unresolvedComments.length})</span>
                <IconChevronDown
                  className={
                    commentsExpanded
                      ? "size-3 rotate-180 transition-transform"
                      : "size-3 transition-transform"
                  }
                />
              </Button>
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
            {commentsExpanded && (
              <div className="flex max-h-44 flex-col divide-y divide-border/60 overflow-y-auto">
                {unresolvedComments.map((comment, idx) => (
                  <div key={`${comment.path}-${idx}`} className="px-2.5 py-2 text-[0.6875rem]">
                    <div className="flex items-center gap-1.5 font-mono text-[0.625rem] text-muted-foreground">
                      <span className="truncate text-foreground">{comment.path}</span>
                      {comment.author && <span>· {comment.author}</span>}
                      {comment.outdated && (
                        <Badge variant="outline" className="h-3.5 px-1 text-[9px]">
                          outdated
                        </Badge>
                      )}
                    </div>
                    <p className="mt-1 line-clamp-4 whitespace-pre-wrap text-muted-foreground">
                      {comment.text}
                    </p>
                  </div>
                ))}
              </div>
            )}
          </div>
        )}
      </div>

      <GitDiffViewer
        patch={patch}
        truncated={pull.filesTruncated}
        emptyMessage="No file patches returned for this PR."
        resetKey={`pr-${pull.number}`}
      />
    </div>
  );
}
