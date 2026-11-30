import type {
  CheckRunPayload,
  FilePayload,
  OpenPullQueuePayload,
  PullCommentsPayload,
  ReviewPayload,
  ReviewThreadsPayload,
} from "./payload-types";
import type {
  GithubCheckRun,
  GithubFileChange,
  GithubPullChecksState,
  GithubPullComment,
  GithubPullDetail,
  GithubPullListEntry,
  GithubPullMergeState,
  GithubPullReviewDecision,
  GithubReviewComment,
} from "./types";

export const TEXT_MAX_CHARS = 20_000;
export const PATCH_MAX_CHARS = 40_000;
export const FILES_LISTED = 100;

const FILE_STATUSES = new Set([
  "added",
  "removed",
  "modified",
  "renamed",
  "copied",
  "changed",
  "unchanged",
]);

export function shapeFiles(files: FilePayload[]): GithubFileChange[] {
  return files.slice(0, FILES_LISTED).map((file) => ({
    path: file.filename,
    oldPath: file.previous_filename ?? null,
    status: FILE_STATUSES.has(file.status)
      ? (file.status as GithubFileChange["status"])
      : "modified",
    additions: file.additions,
    deletions: file.deletions,
    patch: file.patch === undefined ? null : file.patch.slice(0, PATCH_MAX_CHARS),
  }));
}

export function latestReviews(reviews: ReviewPayload[]): GithubPullDetail["reviews"] {
  const latest = new Map<string, GithubPullDetail["reviews"][number]["state"]>();
  for (const review of reviews) {
    if (!review.user) continue;

    const state = review.state.toLowerCase();

    if (state !== "approved" && state !== "changes_requested" && state !== "dismissed") {
      if (!latest.has(review.user.login)) latest.set(review.user.login, "commented");

      continue;
    }

    latest.set(review.user.login, state);
  }
  return [...latest].map(([login, state]) => ({ login, state }));
}

const FAILED = new Set(["failure", "cancelled", "timed_out", "action_required", "startup_failure"]);

function runState(run: CheckRunPayload): GithubCheckRun["state"] {
  if (run.status !== "completed") return "pending";

  return FAILED.has(run.conclusion ?? "") ? "failure" : "success";
}

export function checksOf(runs: CheckRunPayload[] | null): GithubPullDetail["checks"] {
  if (!runs || runs.length === 0) return { state: "none", runs: [] };

  const shaped = runs.map((run): GithubCheckRun => {
    const entry: GithubCheckRun = {
      name: run.name,
      state: runState(run),
      url: run.html_url,
    };

    if (run.id !== undefined) entry.id = run.id;

    const summary = run.output?.summary ?? run.output?.title ?? null;

    if (summary) entry.summary = summary.slice(0, 2000);

    return entry;
  });
  let state: GithubCheckRun["state"] = "success";

  if (shaped.some((run) => run.state === "pending")) state = "pending";

  if (shaped.some((run) => run.state === "failure")) state = "failure";

  return { state, runs: shaped };
}

export const REVIEW_COMMENT_MAX_CHARS = 1000;

export const REVIEW_THREADS_QUERY =
  "query($owner:String!,$name:String!,$number:Int!){repository(owner:$owner,name:$name){pullRequest(number:$number){reviewThreads(first:100){nodes{isResolved isOutdated path comments(first:1){nodes{body author{login}}}}}}}}";

export const PULL_COMMENTS_QUERY =
  "query($owner:String!,$name:String!,$number:Int!){repository(owner:$owner,name:$name){pullRequest(number:$number){comments(first:100){nodes{id body createdAt url author{login}}} reviews(first:100){nodes{id body state submittedAt url author{login}}}}}}";

export const OPEN_PULL_QUEUE_QUERY =
  "query($owner:String!,$name:String!){repository(owner:$owner,name:$name){pullRequests(first:50,states:OPEN,orderBy:{field:UPDATED_AT,direction:DESC}){nodes{number title url isDraft updatedAt additions deletions changedFiles headRefName headRefOid baseRefName mergeable mergeStateStatus reviewDecision author{login} reviewThreads(first:50){nodes{isResolved}} commits(last:1){nodes{commit{statusCheckRollup{state}}}}}}}}";

function rollupChecksState(state: string | undefined): GithubPullChecksState {
  if (state === "SUCCESS") return "success";

  if (state === "FAILURE" || state === "ERROR") return "failure";

  if (state === "PENDING" || state === "EXPECTED") return "pending";

  return "none";
}

function normalizeMergeState(mergeable: string, mergeStateStatus: string): GithubPullMergeState {
  if (mergeable === "CONFLICTING" || mergeStateStatus === "DIRTY") return "conflicting";

  if (mergeStateStatus === "BEHIND") return "behind";

  if (mergeStateStatus === "BLOCKED") return "blocked";

  if (
    mergeStateStatus === "CLEAN" ||
    mergeStateStatus === "HAS_HOOKS" ||
    mergeStateStatus === "UNSTABLE" ||
    mergeable === "MERGEABLE"
  ) {
    return "clean";
  }

  return "unknown";
}

function normalizeReviewDecision(decision: string | null): GithubPullReviewDecision {
  if (decision === "APPROVED") return "approved";

  if (decision === "CHANGES_REQUESTED") return "changes_requested";

  if (decision === "REVIEW_REQUIRED") return "review_required";

  return null;
}

export function shapeOpenPullQueue(payload: OpenPullQueuePayload): GithubPullListEntry[] {
  const nodes = payload.data?.repository?.pullRequests?.nodes ?? [];
  return nodes.flatMap((node) => {
    if (!node) return [];

    const threadNodes = node.reviewThreads?.nodes ?? [];
    const unresolvedThreads = threadNodes.filter((t) => t !== null && !t.isResolved).length;
    const rollupState = node.commits?.nodes?.[0]?.commit?.statusCheckRollup?.state;
    return [
      {
        number: node.number,
        title: node.title,
        url: node.url,
        author: node.author?.login ?? null,
        status: node.isDraft ? "draft" : "open",
        head: node.headRefName,
        headSha: node.headRefOid,
        base: node.baseRefName,
        updatedAt: node.updatedAt,
        additions: node.additions ?? 0,
        deletions: node.deletions ?? 0,
        changedFiles: node.changedFiles ?? 0,
        checksState: rollupChecksState(rollupState),
        mergeState: normalizeMergeState(node.mergeable ?? "", node.mergeStateStatus ?? ""),
        reviewDecision: normalizeReviewDecision(node.reviewDecision ?? null),
        unresolvedThreads,
      },
    ];
  });
}

export function unresolvedComments(payload: ReviewThreadsPayload): GithubReviewComment[] {
  const nodes = payload.data?.repository?.pullRequest?.reviewThreads.nodes ?? [];
  return nodes.flatMap((thread) => {
    const first = thread.comments.nodes[0];

    if (thread.isResolved || !first) return [];

    return [
      {
        author: first.author?.login ?? null,
        path: thread.path,
        text: first.body.slice(0, REVIEW_COMMENT_MAX_CHARS),
        outdated: thread.isOutdated,
      },
    ];
  });
}

function normalizeReviewState(
  state: string,
): "approved" | "changes_requested" | "commented" | "dismissed" {
  const lower = state.toLowerCase();

  if (lower === "approved" || lower === "changes_requested" || lower === "dismissed") {
    return lower;
  }

  return "commented";
}

export function shapePullComments(payload: PullCommentsPayload): GithubPullComment[] {
  const pr = payload.data?.repository?.pullRequest;
  const issueComments: GithubPullComment[] = (pr?.comments?.nodes ?? []).flatMap((node) => {
    if (!node || !node.body.trim()) return [];

    return [
      {
        id: node.id,
        author: node.author?.login ?? null,
        body: node.body.slice(0, TEXT_MAX_CHARS),
        createdAt: node.createdAt,
        url: node.url ?? null,
        kind: "comment",
      },
    ];
  });
  const reviewComments: GithubPullComment[] = (pr?.reviews?.nodes ?? []).flatMap((node) => {
    if (!node || !node.body.trim() || !node.submittedAt) return [];

    return [
      {
        id: node.id,
        author: node.author?.login ?? null,
        body: node.body.slice(0, TEXT_MAX_CHARS),
        createdAt: node.submittedAt,
        url: node.url ?? null,
        kind: "review",
        reviewState: normalizeReviewState(node.state),
      },
    ];
  });
  return [...issueComments, ...reviewComments].sort((a, b) =>
    a.createdAt.localeCompare(b.createdAt),
  );
}
