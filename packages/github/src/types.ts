export type GithubUrls = { apiUrl: string; webUrl: string };

export type GithubFetch = (input: string, init?: RequestInit) => Promise<Response>;

export type GithubValidationError = { resource: string; field: string; code: string };

export type GithubApiErrorDetails = {
  validationErrors: GithubValidationError[];
  rateLimited: boolean;
};

export type GithubRepositoryCreationFailure =
  | "already-exists"
  | "invalid-name"
  | "authentication"
  | "permission"
  | "validation"
  | "unknown";

export type GithubBranchSummary = {
  name: string;
  isDefault: boolean;
  protected: boolean;
  ahead: number;
  behind: number;
  lastCommit: { sha: string; message: string; author: string | null; date: string } | null;
  pull: { number: number; title: string } | null;
};

export type GithubConfig = {
  appId: string;
  privateKey: string;
  slug: string;
  clientId: string;
  clientSecret: string;
  apiUrl: string;
  webUrl: string;
};

export type GithubPullRequest = {
  number: number;
  url: string;
  title: string;
  branch: string;
  state: "open" | "closed" | "merged";
};

export type GithubUserGrant = {
  accessToken: string;
  expiresAt: number | null;
  refreshToken: string | null;
  refreshExpiresAt: number | null;
};

export type GithubUserProfile = { id: number; login: string; name: string | null };

export type GithubIdentity = GithubUserProfile;

export type GithubUserToken = { token: string; identity: GithubIdentity };

export type GithubTreeEntry = { name: string; path: string; type: "file" | "directory" };

export type GithubRepository = {
  fullName: string;
  cloneUrl: string;
  defaultBranch: string;
  private: boolean;
};

export type GithubNewRepository = GithubRepository & { id: number };

export type GithubCreateRepositoryInput = {
  owner: string;
  name: string;
  private: boolean;
  accountType: GithubInstallationAccountType;
  userToken: string | null;
};

export type GithubInstallationAccountType = "user" | "organization";

export type GithubInstallation = {
  installationId: number;
  accountLogin: string;
  accountType: GithubInstallationAccountType;
  selectedRepositories: boolean;
  canCreateRepositories: boolean;
};

export type GithubFile = { path: string; text: string; truncated: boolean };

export type GithubReadme = { name: string; path: string; text: string; truncated: boolean };

export type GithubCommit = {
  sha: string;
  message: string;
  author: string | null;
  authorAvatar: string | null;
  date: string;
  parents: string[];
  refs: string[];
  tags: string[];
};

export type GithubCommitPage = { commits: GithubCommit[]; hasMore: boolean };

export type GithubCommitFilters = {
  author?: string;
  since?: string;
  until?: string;
  path?: string;
  branch?: string;
};

export type GithubTrackedKind = "pull" | "issue";

export type GithubTrackedState = "open" | "closed" | "merged" | "all";

export type GithubTrackedFilters = {
  author?: string;
  reviewRequested?: string;
  review?: "required" | "approved" | "changes_requested";
  checks?: "success" | "failure" | "pending";
  label?: string;
  draft?: boolean;
  staleDays?: number;
  text?: string;
  sort?: "updated" | "oldest" | "created" | "comments";
};

export type GithubTrackedItem = {
  number: number;
  title: string;
  url: string;
  author: string | null;
  status: "open" | "draft" | "merged" | "closed";
  comments: number;
  updatedAt: string;
  labels: string[];
};

export type GithubTrackedPage = { items: GithubTrackedItem[]; total: number; hasMore: boolean };

export type GithubFileChange = {
  path: string;
  oldPath: string | null;
  status: "added" | "removed" | "modified" | "renamed" | "copied" | "changed" | "unchanged";
  additions: number;
  deletions: number;
  patch: string | null;
};

export type GithubPullDetail = {
  number: number;
  title: string;
  body: string;
  url: string;
  status: "open" | "draft" | "merged" | "closed";
  author: string | null;
  base: string;
  head: string;
  headSha?: string;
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
  checks: { state: "success" | "failure" | "pending" | "none"; runs: GithubCheckRun[] };
  files: GithubFileChange[];
  filesTruncated: boolean;
};

export type GithubCheckRun = {
  id?: number;
  name: string;
  state: "success" | "failure" | "pending";
  url: string | null;
  summary?: string | null;
};

export type GithubPullChecksState = "success" | "failure" | "pending" | "none";

export type GithubPullMergeState = "clean" | "conflicting" | "behind" | "blocked" | "unknown";

export type GithubPullReviewDecision = "approved" | "changes_requested" | "review_required" | null;

export type GithubPullListEntry = {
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
  checksState: GithubPullChecksState;
  mergeState: GithubPullMergeState;
  reviewDecision: GithubPullReviewDecision;
  unresolvedThreads: number;
};

export type GithubCreatePullInput = {
  title: string;
  body?: string;
  head: string;
  base: string;
  draft?: boolean;
};

export type GithubReviewPullInput = {
  event: "APPROVE" | "REQUEST_CHANGES" | "COMMENT";
  body?: string;
};

export type GithubMergePullInput = {
  method: "merge" | "squash" | "rebase" | "enqueue";
  commitTitle?: string;
  commitMessage?: string;
};

export type GithubMergePullResult = {
  merged: boolean;
  queued: boolean;
  message: string;
  sha?: string;
};

export type GithubCheckLogResult = {
  checkRunId: number;
  name: string;
  summary: string | null;
  text: string | null;
  logs: string | null;
  url: string | null;
};

export type GithubCommitDetail = {
  sha: string;
  message: string;
  author: string | null;
  date: string;
  url: string;
  parents: string[];
  additions: number;
  deletions: number;
  files: GithubFileChange[];
  filesTruncated: boolean;
};

export type GithubReviewComment = {
  author: string | null;
  path: string;
  text: string;
  outdated: boolean;
};

export type GithubPullComment = {
  id: string;
  author: string | null;
  body: string;
  createdAt: string;
  url: string | null;
  kind: "comment" | "review";
  reviewState?: "approved" | "changes_requested" | "commented" | "dismissed";
};
