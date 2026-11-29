import type {
  GithubCheckLogResult,
  GithubPullComment,
  GithubPullDetail,
  GithubPullListEntry,
  GithubReviewComment,
} from "@aven/github/types";
import type {
  GitBranchInfo,
  GitCommitDiffResult,
  GitCommitEntry,
  GitConflictState,
  GitWipSummary,
  GitWorktreeInfo,
  GitWorkspaceStatusFile,
} from "@aven/protocol/types";

import type { ThreadPullRequest } from "../threads/types";

export type GitCenterMode = "live" | "readonly";

export type GitCenterModeReason =
  | "ok"
  | "runner_offline"
  | "runner_outdated"
  | "github_only"
  | "not_a_repo";

export type GitCenterPullThreadLink = {
  id: string;
  title: string;
  running: boolean;
  canMutate: boolean;
};

export type GitCenterPullItem = GithubPullListEntry & {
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
  pullRequests: ThreadPullRequest[];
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

export type GitCenterCommitDetail = GitCommitDiffResult & {
  url?: string;
};

export type GitCenterPullDetailResponse = {
  pull: GithubPullDetail;
  unresolvedComments: GithubReviewComment[];
  comments: GithubPullComment[];
  githubConnected: boolean;
  thread: GitCenterPullThreadLink | null;
};

export type GitCenterCheckLogResponse = GithubCheckLogResult & {
  scopeRequired?: boolean;
};

export type GitCenterHandoffResult = {
  threadId: string;
  created: boolean;
};
