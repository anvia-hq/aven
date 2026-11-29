import type {
  GitActionPayload,
  GitBranchInfo,
  GitCommitEntry,
  GitConflictState,
  GitWipSummary,
  GitWorktreeInfo,
  GitWorkspaceStatusFile,
  GraphRow,
} from "@aven/protocol/types";

export type GitPullChecksState = "success" | "failure" | "pending" | "none";

export type GitPullMergeState = "clean" | "conflicting" | "behind" | "blocked" | "unknown";

export type GitPullReviewDecision = "approved" | "changes_requested" | "review_required" | null;

export type GitPullCheckRun = {
  id?: number;
  name: string;
  state: "success" | "failure" | "pending";
  url: string | null;
  summary?: string | null;
};

export type GitPullFileChange = {
  path: string;
  oldPath: string | null;
  status: "added" | "removed" | "modified" | "renamed" | "copied" | "changed" | "unchanged";
  additions: number;
  deletions: number;
  patch: string | null;
};

export type GitCenterPullThreadLink = {
  id: string;
  title: string;
  running: boolean;
  canMutate: boolean;
};

export type GitCenterPullItem = {
  number: number;
  title: string;
  url: string;
  author: string | null;
  status: "open" | "draft" | "merged" | "closed";
  head: string;
  headSha: string;
  base: string;
  updatedAt: string;
  additions: number;
  deletions: number;
  changedFiles: number;
  checksState: GitPullChecksState;
  mergeState: GitPullMergeState;
  reviewDecision: GitPullReviewDecision;
  unresolvedThreads: number;
  projectId: string;
  projectName: string;
  repoFullName: string;
  thread: GitCenterPullThreadLink | null;
};

export type GitCenterQueueResponse = {
  pulls: GitCenterPullItem[];
  githubConnected: boolean;
  projectCount: number;
};

export type GitPullDetail = {
  number: number;
  title: string;
  body: string;
  url: string;
  status: "open" | "draft" | "merged" | "closed";
  author: string | null;
  base: string;
  head: string;
  additions: number;
  deletions: number;
  changedFiles: number;
  commits: number;
  comments: number;
  createdAt: string;
  updatedAt: string;
  mergeable: boolean | null;
  reviews: { login: string; state: "approved" | "changes_requested" | "commented" | "dismissed" }[];
  requestedReviewers: string[];
  checks: { state: GitPullChecksState; runs: GitPullCheckRun[] };
  files: GitPullFileChange[];
  filesTruncated: boolean;
};

export type GitReviewComment = {
  author: string | null;
  path: string;
  text: string;
  outdated: boolean;
};

export type GitPullComment = {
  id: string;
  author: string | null;
  body: string;
  createdAt: string;
  url: string | null;
  kind: "comment" | "review";
  reviewState?: "approved" | "changes_requested" | "commented" | "dismissed";
};

export type GitCheckLogResult = {
  checkRunId: number;
  name: string;
  summary: string | null;
  text: string | null;
  logs: string | null;
  url: string | null;
};

export type GitCenterMode = "live" | "readonly";

export type GitCenterModeReason =
  | "ok"
  | "runner_offline"
  | "runner_outdated"
  | "github_only"
  | "not_a_repo";

export type GitCenterView = "pulls" | "unshipped" | "history";

export type PullTriageBucket = "ready" | "attention" | "running" | "draft";

export type PullPrimaryAction =
  | "merge"
  | "fix_ci"
  | "resolve_conflicts"
  | "address_reviews"
  | "update_branch"
  | null;

export type GitThreadPullRef = {
  number: number;
  url: string;
  branch: string;
  title: string;
  state: "open" | "closed" | "merged";
};

export type GitCenterThreadOverlay = {
  id: string;
  title: string;
  branch: string | null;
  headSha: string | null;
  ahead: number;
  behind: number;
  running: boolean;
  canMutate: boolean;
  wip: GitWipSummary;
  conflicts: GitConflictState | null;
  pullRequests: GitThreadPullRef[];
  updatedAt: string;
};

export type GitCenterOverview = {
  project: {
    id: string;
    name: string;
    repoFullName: string | null;
    directory: string | null;
    runtimeId: string | null;
    defaultBranch: string | null;
  };
  mode: GitCenterMode;
  modeReason: GitCenterModeReason;
  githubConnected: boolean;
  headBranch: string | null;
  headSha: string | null;
  detached: boolean;
  defaultBranch: string | null;
  ahead: number;
  behind: number;
  branches: GitBranchInfo[];
  worktrees: GitWorktreeInfo[];
  conflicts: GitConflictState | null;
  wip: GitWipSummary;
  threads: GitCenterThreadOverlay[];
  pulls: GitCenterPullItem[];
};

export type GitCenterCommitsResponse = {
  commits: GitCommitEntry[];
  hasMore: boolean;
};

export type GitCenterTarget = { kind: "project" } | { kind: "thread"; threadId: string };

export type GitCenterInspector =
  | { kind: "wip" }
  | { kind: "commit"; sha: string }
  | { kind: "pr"; number: number };

export type GitCenterCommitFilters = {
  search: string;
  branch: string | null;
};

export type GitCenterWorkspaceResponse = {
  target: { kind: "project" } | { kind: "thread"; threadId: string; title: string };
  running: boolean;
  canMutate: boolean;
  branch: string | null;
  headSha: string | null;
  detached: boolean;
  conflicts: GitConflictState | null;
  files: GitWorkspaceStatusFile[];
  patch: string;
  truncated: boolean;
  wip: GitWipSummary;
};

export type GitCenterCommitDetail = {
  sha: string;
  message: string;
  body: string;
  author: string | null;
  authorEmail: string | null;
  date: string;
  parents: string[];
  patch: string;
  truncated: boolean;
  additions: number;
  deletions: number;
  filesChanged: number;
  url?: string;
};

export type GitCenterPullDetailResponse = {
  pull: GitPullDetail;
  unresolvedComments: GitReviewComment[];
  comments: GitPullComment[];
  githubConnected: boolean;
  thread: GitCenterPullThreadLink | null;
};

export type GitCenterCheckLogResponse = GitCheckLogResult & {
  scopeRequired?: boolean;
};

export type GitCenterActionResult = {
  ok: boolean;
  summary: string;
  conflicts?: GitConflictState | null;
  output?: string;
};

export type GitCenterHandoffInput =
  | { kind: "start_from_ref"; ref: string; prompt?: string; runtimeId?: string }
  | {
      kind: "resolve_conflicts";
      threadId: string;
      operation: "merge" | "rebase" | "cherry-pick" | "revert";
      files: string[];
    }
  | {
      kind: "fix_ci";
      pullNumber: number;
      branch: string;
      checkName?: string;
      logSnippet?: string;
      runtimeId?: string;
    }
  | {
      kind: "address_reviews";
      pullNumber: number;
      branch: string;
      runtimeId?: string;
    }
  | {
      kind: "resolve_pr_conflicts";
      pullNumber: number;
      branch: string;
      base: string;
      runtimeId?: string;
    }
  | {
      kind: "ship_thread";
      threadId: string;
    };

export type GitCenterHandoffResult = {
  threadId: string;
  created: boolean;
};

export type GraphDisplayRow =
  | {
      kind: "wip";
      id: string;
      target: GitCenterTarget;
      label: string;
      branch: string | null;
      wip: GitWipSummary;
      conflicts: GitConflictState | null;
      running: boolean;
      graph: GraphRow;
    }
  | {
      kind: "commit";
      id: string;
      commit: GitCommitEntry;
      isHead: boolean;
      threads: GitCenterThreadOverlay[];
      pulls: GitCenterPullItem[];
      graph: GraphRow;
    };

export type GitHygieneSummary = {
  mergedBranches: GitBranchInfo[];
  goneBranches: GitBranchInfo[];
  removableWorktrees: GitWorktreeInfo[];
  totalCount: number;
};

export type GitConfirmRequest = {
  title: string;
  description: string;
  confirmLabel: string;
  action: GitActionPayload;
  target: GitCenterTarget;
};
