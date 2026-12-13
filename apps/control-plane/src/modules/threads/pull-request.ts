import { threadBranch } from "@aven/protocol/thread-branch";

import type { ThreadPullRequest } from "./types";

type Deps = {
  thread: (
    organizationId: string,
    id: string,
  ) => Promise<{ projectId: string; branchPrefix?: string | null } | null>;
  project: (
    organizationId: string,
    projectId: string,
  ) => Promise<{
    githubInstallationId: string | null;
    repoFullName: string | null;
    defaultBranch?: string | null;
  } | null>;
  find: (
    installationRowId: string,
    fullName: string,
    branchPrefix: string,
  ) => Promise<ThreadPullRequest[]>;
  branch?: (organizationId: string, threadId: string) => Promise<string | null>;
  findByBranch?: (
    installationRowId: string,
    fullName: string,
    branch: string,
  ) => Promise<ThreadPullRequest[] | null>;
  save: (threadId: string, pullRequests: ThreadPullRequest[]) => Promise<void>;
};

function mergePullRequests(
  primary: readonly ThreadPullRequest[],
  extra: readonly ThreadPullRequest[],
): ThreadPullRequest[] {
  if (extra.length === 0) return [...primary];

  const seen = new Set<number>();
  const merged: ThreadPullRequest[] = [];
  for (const pull of [...primary, ...extra]) {
    if (seen.has(pull.number)) continue;

    seen.add(pull.number);
    merged.push(pull);
  }
  return merged.sort((a, b) => b.number - a.number);
}

export function createPullRequestSync(deps: Deps) {
  return async (thread: { id: string; organizationId: string }) => {
    const row = await deps.thread(thread.organizationId, thread.id);

    if (!row) return [];

    const project = await deps.project(thread.organizationId, row.projectId);

    if (!project?.githubInstallationId || !project.repoFullName) return [];

    const prefix = threadBranch(thread.id, row.branchPrefix);
    const [found, currentBranch] = await Promise.all([
      deps.find(project.githubInstallationId, project.repoFullName, prefix),
      deps.branch ? deps.branch(thread.organizationId, thread.id).catch(() => null) : null,
    ]);

    const isExternalBranch =
      currentBranch !== null &&
      currentBranch !== "" &&
      currentBranch !== project.defaultBranch &&
      currentBranch !== prefix &&
      !currentBranch.startsWith(`${prefix}-`);

    const byBranch =
      isExternalBranch && deps.findByBranch
        ? ((await deps
            .findByBranch(project.githubInstallationId, project.repoFullName, currentBranch)
            .catch(() => null)) ?? [])
        : [];

    const merged = mergePullRequests(found, byBranch);
    await deps.save(thread.id, merged);
    return merged;
  };
}
