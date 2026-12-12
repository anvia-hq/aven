import { db } from "@aven/db/client";
import { githubInstallations } from "@aven/db/schema/github-installations";
import { github, GithubApiError } from "@aven/github/client";
import type { GithubPullListEntry } from "@aven/github/types";
import { isDriving } from "@aven/protocol/drivers";
import type {
  GitActionResult,
  GitCommitDiffResult,
  GitCommitEntry,
  GitCommitsResult,
  GitSnapshotResult,
  GitThreadWorkspaceSummary,
  GitThreadWorkspacesResult,
  GitWipSummary,
  GitWorkspaceStatusResult,
  GitWorkspaceTarget,
} from "@aven/protocol/types";
import { isCloudTemplate } from "@aven/sandbox/cloud-config";
import {
  ConflictError,
  describeError,
  ForbiddenError,
  NotFoundError,
  UnavailableError,
  UnprocessableError,
} from "@aven/server-kit/errors";
import { and, eq, inArray } from "drizzle-orm";

import { githubUserTokenService } from "../github/user-tokens";
import { projectsService } from "../projects/service";
import type { RuntimeConnection } from "../runtimes/hub";
import { runtimesService } from "../runtimes/service";
import type { RunManager } from "../runs/service";
import type { createThreadMessages } from "../threads/messages";
import { threadsService } from "../threads/service";
import type { ThreadPullRequest, Viewer } from "../threads/types";
import type {
  CommitsQuery,
  CreatePullBody,
  GitActionBody,
  HandoffBody,
  MergePullBody,
  ReviewPullBody,
  UpdatePullStateBody,
  WorkspaceQuery,
} from "./schema";
import type {
  GitCenterCheckLogResponse,
  GitCenterCommitDetail,
  GitCenterCommitsResponse,
  GitCenterHandoffResult,
  GitCenterModeReason,
  GitCenterOverview,
  GitCenterPullDetailResponse,
  GitCenterPullItem,
  GitCenterPullThreadLink,
  GitCenterQueueResponse,
  GitCenterThreadOverlay,
  GitCenterWorkspaceResponse,
} from "./types";

const SNAPSHOT_TIMEOUT_MS = 8_000;
const THREAD_SCAN_TIMEOUT_MS = 2_500;
const UNRESPONSIVE_RUNTIME_COOLDOWN_MS = 30_000;
const MAX_OTHER_RUNTIMES = 8;
const ACTION_TIMEOUT_MS = 100_000;
const QUEUE_CONCURRENCY = 4;
const UNKNOWN_CALL_RE = /unknown call/i;
const TIMEOUT_ERROR_RE = /did not answer/i;
const HEX_SHA_RE = /^[0-9a-f]{4,40}$/i;

function emptyWip(): GitWipSummary {
  return { staged: 0, unstaged: 0, untracked: 0, conflicted: 0, additions: 0, deletions: 0 };
}

async function mapLimit<T, R>(
  items: readonly T[],
  limit: number,
  worker: (item: T) => Promise<R>,
): Promise<R[]> {
  const results: R[] = Array.from({ length: items.length });
  let next = 0;

  const run = async () => {
    while (next < items.length) {
      const idx = next++;
      results[idx] = await worker(items[idx]!);
    }
  };

  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, run));
  return results;
}

function patchFromGithubFiles(
  files: { path: string; oldPath: string | null; status: string; patch: string | null }[],
) {
  return files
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
}

function mapGithubWriteError(error: unknown): never {
  if (error instanceof GithubApiError) {
    if (error.status === 403) {
      throw new ForbiddenError(
        "Reconnect your GitHub account in Settings > GitHub to grant write permissions for this action",
      );
    }

    if (error.status === 404) {
      throw new NotFoundError("Pull request or repository not found on GitHub");
    }

    if (error.status === 405 || error.status === 409 || error.status === 422) {
      throw new ConflictError(error.message);
    }
  }

  throw error;
}

type ActiveThreadRow = {
  id: string;
  projectId: string;
  runtimeId: string | null;
  title: string;
  createdBy: string;
  drivingUntil: Date | null;
  updatedAt: Date;
  pullRequests: ThreadPullRequest[];
};

export function createGitCenterService(
  hub: { get(runtimeId: string): Pick<RuntimeConnection, "call"> | undefined },
  runs: Pick<RunManager, "isRunning">,
  messages: Pick<ReturnType<typeof createThreadMessages>, "send">,
) {
  const inFlightOverviews = new Map<
    string,
    { token: symbol; promise: Promise<GitCenterOverview> }
  >();
  const inFlightQueues = new Map<
    string,
    { token: symbol; promise: Promise<GitCenterQueueResponse> }
  >();
  const inFlightCommits = new Map<
    string,
    { token: symbol; promise: Promise<GitCenterCommitsResponse> }
  >();
  const unresponsiveRuntimes = new Map<string, number>();

  function coalesce<T>(
    store: Map<string, { token: symbol; promise: Promise<T> }>,
    key: string,
    factory: () => Promise<T>,
  ): Promise<T> {
    const existing = store.get(key);

    if (existing) return existing.promise;

    const token = Symbol();
    const promise = factory().finally(() => {
      if (store.get(key)?.token === token) store.delete(key);
    });
    store.set(key, { token, promise });
    return promise;
  }

  async function requireProject(organizationId: string, projectId: string) {
    const project = await projectsService.get(organizationId, projectId);

    if (!project) throw new NotFoundError("Project not found");

    return project;
  }

  async function installationOf(
    organizationId: string,
    project: { githubInstallationId: string | null; repoFullName: string | null },
  ) {
    if (!project.githubInstallationId || !project.repoFullName || !github.configured) return null;

    const [row] = await db
      .select({ installationId: githubInstallations.installationId })
      .from(githubInstallations)
      .where(
        and(
          eq(githubInstallations.id, project.githubInstallationId),
          eq(githubInstallations.organizationId, organizationId),
        ),
      );

    if (!row) return null;

    return { installationId: row.installationId, repo: project.repoFullName };
  }

  async function requireGithubRepo(
    organizationId: string,
    project: { githubInstallationId: string | null; repoFullName: string | null },
  ) {
    const found = await installationOf(organizationId, project);

    if (!found) {
      throw new UnprocessableError("This project is not connected to a GitHub repository");
    }

    return found;
  }

  async function requireUserGithubToken(userId: string) {
    const grant = await githubUserTokenService.use(userId);

    if (!grant) {
      throw new UnprocessableError(
        "Connect your GitHub account in Settings > GitHub to perform PR actions",
      );
    }

    return grant;
  }

  async function canUseProjectRuntime(
    organizationId: string,
    userId: string,
    runtimeId: string | null,
  ) {
    if (!runtimeId) return null;

    const connected = hub.get(runtimeId);

    if (!connected) return null;

    const runtime = await runtimesService.get(organizationId, runtimeId, userId);

    if (!runtime) return null;

    return connected;
  }

  function linkPullToThread(
    viewer: Viewer,
    pull: { number: number; head: string },
    projectThreads: readonly ActiveThreadRow[],
  ): GitCenterPullThreadLink | null {
    const byNumber = projectThreads.find((t) =>
      t.pullRequests.some((pr) => pr.number === pull.number),
    );
    const match =
      byNumber ??
      projectThreads.find((t) =>
        t.pullRequests.some((pr) => pr.branch === pull.head && pr.state === "open"),
      );

    if (!match) return null;

    return {
      id: match.id,
      title: match.title,
      running: runs.isRunning(match.id),
      canMutate: match.createdBy === viewer.userId || isDriving(match.drivingUntil),
    };
  }

  function shapePullItems(
    viewer: Viewer,
    project: { id: string; name: string; repoFullName: string | null },
    pulls: readonly GithubPullListEntry[],
    projectThreads: readonly ActiveThreadRow[],
  ): GitCenterPullItem[] {
    const repo = project.repoFullName ?? project.name;
    return pulls.map((pull) => ({
      ...pull,
      projectId: project.id,
      projectName: project.name,
      repoFullName: repo,
      thread: linkPullToThread(viewer, pull, projectThreads),
    }));
  }

  async function scanOtherRuntimeThreads(
    viewer: Viewer,
    projectThreads: readonly ActiveThreadRow[],
    alreadyScannedRuntimeId: string | null,
  ): Promise<GitThreadWorkspaceSummary[]> {
    const now = Date.now();
    const byRuntime = new Map<string, string[]>();

    for (const thread of projectThreads) {
      if (!thread.runtimeId || thread.runtimeId === alreadyScannedRuntimeId) continue;

      const blockedUntil = unresponsiveRuntimes.get(thread.runtimeId);

      if (blockedUntil !== undefined) {
        if (blockedUntil > now) continue;

        unresponsiveRuntimes.delete(thread.runtimeId);
      }

      const existing = byRuntime.get(thread.runtimeId);

      if (existing) {
        existing.push(thread.id);
        continue;
      }

      if (byRuntime.size >= MAX_OTHER_RUNTIMES) continue;

      byRuntime.set(thread.runtimeId, [thread.id]);
    }

    if (byRuntime.size === 0) return [];

    const batches = await Promise.all(
      [...byRuntime.entries()].map(async ([runtimeId, threadIds]) => {
        const runner = await canUseProjectRuntime(viewer.organizationId, viewer.userId, runtimeId);

        if (!runner) return [];

        try {
          const result = (await runner.call(
            "git.threadWorkspaces",
            { threadIds },
            THREAD_SCAN_TIMEOUT_MS,
          )) as GitThreadWorkspacesResult;
          unresponsiveRuntimes.delete(runtimeId);
          return result.workspaces ?? [];
        } catch (error) {
          if (TIMEOUT_ERROR_RE.test(describeError(error))) {
            unresponsiveRuntimes.set(runtimeId, Date.now() + UNRESPONSIVE_RUNTIME_COOLDOWN_MS);
          }

          return [];
        }
      }),
    );

    return batches.flat();
  }

  async function requireDrivableProjectThread(
    viewer: Viewer,
    projectId: string,
    threadId: string,
    forbiddenMessage: string,
  ) {
    const thread = await threadsService.readable(viewer, threadId);

    if (thread.projectId !== projectId) throw new NotFoundError("Thread not in this project");

    try {
      await threadsService.drivable(viewer, thread.id);
    } catch {
      throw new ForbiddenError(forbiddenMessage);
    }

    return thread;
  }

  async function resolveRuntimeForNewThread(
    viewer: Viewer,
    project: { directory: string | null; runtimeId: string | null },
    requestedRuntimeId?: string,
  ): Promise<string | undefined> {
    if (project.directory) return project.runtimeId ?? undefined;

    if (requestedRuntimeId) return requestedRuntimeId;

    if (project.runtimeId) return project.runtimeId;

    const available = await runtimesService.list(viewer.organizationId, viewer.userId);
    const preferred =
      available.find((runtime) => isCloudTemplate(runtime.id)) ??
      available.find((runtime) => hub.get(runtime.id) !== undefined) ??
      available[0];
    return preferred?.id;
  }

  function pullRecordFromDetail(
    detail: {
      number: number;
      url: string;
      head: string;
      title: string;
      status: "open" | "draft" | "merged" | "closed";
    },
    fallbackBranch: string,
  ): ThreadPullRequest {
    return {
      number: detail.number,
      url: detail.url,
      branch: detail.head || fallbackBranch,
      title: detail.title,
      state: detail.status === "draft" ? "open" : detail.status,
    };
  }

  async function resolvePullRecord(
    organizationId: string,
    project: { githubInstallationId: string | null; repoFullName: string | null },
    input: { pullNumber: number; branch: string; title: string; pull?: ThreadPullRequest },
  ): Promise<ThreadPullRequest | null> {
    if (input.pull) return input.pull;

    const ghRepo = await installationOf(organizationId, project);

    if (ghRepo) {
      const detail = await github
        .pull(ghRepo.installationId, ghRepo.repo, input.pullNumber)
        .catch(() => null);

      if (detail) return pullRecordFromDetail(detail, input.branch);
    }

    if (!project.repoFullName) return null;

    return {
      number: input.pullNumber,
      url: `https://github.com/${project.repoFullName}/pull/${input.pullNumber}`,
      branch: input.branch,
      title: input.title,
      state: "open",
    };
  }

  async function dispatchToPullThread(
    viewer: Viewer,
    project: {
      id: string;
      directory: string | null;
      runtimeId: string | null;
      githubInstallationId: string | null;
      repoFullName: string | null;
    },
    input: {
      pullNumber: number;
      branch: string;
      title: string;
      prompt: string;
      runtimeId?: string;
      pull?: ThreadPullRequest;
    },
  ): Promise<GitCenterHandoffResult> {
    const linked = await threadsService.findForPull(
      viewer,
      project.id,
      input.pullNumber,
      input.branch,
    );

    if (linked) {
      const drivable = await threadsService.drivable(viewer, linked.id).catch(() => null);

      if (drivable) {
        if (runs.isRunning(linked.id)) {
          throw new ConflictError("This pull request's thread already has an active run");
        }

        await messages.send(viewer.organizationId, viewer.userId, linked.id, {
          prompt: input.prompt,
        });
        return { threadId: linked.id, created: false };
      }
    }

    const runtimeId = await resolveRuntimeForNewThread(viewer, project, input.runtimeId);
    const thread = await threadsService.create(viewer.organizationId, viewer.userId, {
      projectId: project.id,
      title: input.title.slice(0, 120),
      runtimeId,
    });
    const pullRecord = await resolvePullRecord(viewer.organizationId, project, input);

    if (pullRecord) {
      await threadsService.savePullRequests(thread.id, [pullRecord]);
    }

    await messages.send(viewer.organizationId, viewer.userId, thread.id, {
      prompt: input.prompt,
    });
    return { threadId: thread.id, created: true };
  }

  async function buildQueue(viewer: Viewer): Promise<GitCenterQueueResponse> {
    const [allProjects, activeThreads, userToken] = await Promise.all([
      projectsService.list(viewer.organizationId),
      threadsService.listActiveForGitCenter(viewer, { onlyWithPullRequests: true, limit: 200 }),
      githubUserTokenService.use(viewer.userId).catch(() => null),
    ]);

    const ghProjects = github.configured
      ? allProjects.filter((p) => Boolean(p.githubInstallationId && p.repoFullName))
      : [];

    if (ghProjects.length === 0) {
      return {
        pulls: [],
        githubConnected: userToken !== null,
        projectCount: allProjects.length,
      };
    }

    const installationIds = [
      ...new Set(
        ghProjects.flatMap((p) => (p.githubInstallationId ? [p.githubInstallationId] : [])),
      ),
    ];
    const installationRows = await db
      .select({
        id: githubInstallations.id,
        installationId: githubInstallations.installationId,
      })
      .from(githubInstallations)
      .where(
        and(
          eq(githubInstallations.organizationId, viewer.organizationId),
          inArray(githubInstallations.id, installationIds),
        ),
      );
    const installationMap = new Map(installationRows.map((row) => [row.id, row.installationId]));

    const threadsByProject = new Map<string, ActiveThreadRow[]>();

    for (const thread of activeThreads) {
      const list = threadsByProject.get(thread.projectId) ?? [];
      list.push(thread);
      threadsByProject.set(thread.projectId, list);
    }

    const perProject = await mapLimit(ghProjects, QUEUE_CONCURRENCY, async (project) => {
      const ghInstId = project.githubInstallationId
        ? installationMap.get(project.githubInstallationId)
        : undefined;

      if (!ghInstId || !project.repoFullName) return [];

      const rawPulls = await github
        .listPulls(ghInstId, project.repoFullName, "open")
        .catch(() => []);
      return shapePullItems(viewer, project, rawPulls, threadsByProject.get(project.id) ?? []);
    });

    const pulls = perProject.flat().sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));

    return {
      pulls,
      githubConnected: userToken !== null,
      projectCount: allProjects.length,
    };
  }

  async function buildOverview(viewer: Viewer, projectId: string): Promise<GitCenterOverview> {
    const project = await requireProject(viewer.organizationId, projectId);
    const [projectThreads, ghRepo, userToken] = await Promise.all([
      threadsService.listActiveForGitCenter(viewer, { projectId: project.id, limit: 25 }),
      installationOf(viewer.organizationId, project),
      githubUserTokenService.use(viewer.userId).catch(() => null),
    ]);

    const pullsPromise = ghRepo
      ? github.listPulls(ghRepo.installationId, ghRepo.repo, "open").catch(() => [])
      : Promise.resolve([]);

    const runner = project.directory
      ? await canUseProjectRuntime(viewer.organizationId, viewer.userId, project.runtimeId)
      : null;

    const sameRuntimeThreadIds = projectThreads.flatMap((t) =>
      t.runtimeId === project.runtimeId ? [t.id] : [],
    );

    const otherWorkspacesPromise = scanOtherRuntimeThreads(
      viewer,
      projectThreads,
      runner ? project.runtimeId : null,
    );

    let runnerSnapshot: GitSnapshotResult | null = null;
    let modeReason: GitCenterModeReason = "ok";

    if (runner && project.directory) {
      try {
        runnerSnapshot = (await runner.call(
          "git.snapshot",
          {
            folder: project.directory,
            threadIds: sameRuntimeThreadIds,
          },
          SNAPSHOT_TIMEOUT_MS,
        )) as GitSnapshotResult;

        if (!runnerSnapshot.isRepo) {
          modeReason = "not_a_repo";
          runnerSnapshot = null;
        }
      } catch (error) {
        const reason = describeError(error);
        modeReason = UNKNOWN_CALL_RE.test(reason) ? "runner_outdated" : "runner_offline";
        runnerSnapshot = null;
      }
    } else if (project.directory) {
      modeReason = "runner_offline";
    } else {
      modeReason = "github_only";
    }

    const [rawPulls, otherWorkspaces] = await Promise.all([pullsPromise, otherWorkspacesPromise]);
    const pulls = shapePullItems(viewer, project, rawPulls, projectThreads);

    const wsMap = new Map<string, GitThreadWorkspaceSummary>();

    for (const ws of runnerSnapshot?.threadWorkspaces ?? []) {
      wsMap.set(ws.threadId, ws);
    }

    for (const ws of otherWorkspaces) {
      if (!wsMap.has(ws.threadId)) wsMap.set(ws.threadId, ws);
    }

    const threads: GitCenterThreadOverlay[] = projectThreads.map((thread) => {
      const ws = wsMap.get(thread.id);
      const canMutate =
        ws !== undefined && (thread.createdBy === viewer.userId || isDriving(thread.drivingUntil));
      return {
        id: thread.id,
        title: thread.title,
        branch: ws?.branch ?? thread.pullRequests[0]?.branch ?? null,
        headSha: ws?.headSha ?? null,
        ahead: ws?.ahead ?? 0,
        behind: ws?.behind ?? 0,
        running: runs.isRunning(thread.id),
        canMutate,
        wip: ws?.wip ?? emptyWip(),
        conflicts: ws?.conflicts ?? null,
        pullRequests: thread.pullRequests,
        updatedAt: thread.updatedAt.toISOString(),
      };
    });

    if (runnerSnapshot) {
      const defaultBranch = runnerSnapshot.defaultBranch ?? project.defaultBranch;
      return {
        project: {
          id: project.id,
          name: project.name,
          repoFullName: project.repoFullName,
          directory: project.directory,
          runtimeId: project.runtimeId,
          defaultBranch,
        },
        mode: "live",
        modeReason: "ok",
        githubConnected: userToken !== null,
        headBranch: runnerSnapshot.headBranch,
        headSha: runnerSnapshot.headSha,
        detached: runnerSnapshot.detached,
        defaultBranch,
        ahead: runnerSnapshot.ahead ?? 0,
        behind: runnerSnapshot.behind ?? 0,
        branches: runnerSnapshot.branches,
        worktrees: runnerSnapshot.worktrees,
        conflicts: runnerSnapshot.conflicts,
        wip: runnerSnapshot.wip,
        threads,
        pulls,
      };
    }

    const defaultBranch = project.defaultBranch ?? "main";
    return {
      project: {
        id: project.id,
        name: project.name,
        repoFullName: project.repoFullName,
        directory: project.directory,
        runtimeId: project.runtimeId,
        defaultBranch,
      },
      mode: "readonly",
      modeReason,
      githubConnected: userToken !== null,
      headBranch: defaultBranch,
      headSha: null,
      detached: false,
      defaultBranch,
      ahead: 0,
      behind: 0,
      branches: [],
      worktrees: [],
      conflicts: null,
      wip: emptyWip(),
      threads,
      pulls,
    };
  }

  async function buildCommits(
    viewer: Viewer,
    projectId: string,
    query: CommitsQuery,
  ): Promise<GitCenterCommitsResponse> {
    const project = await requireProject(viewer.organizationId, projectId);
    const runner = project.directory
      ? await canUseProjectRuntime(viewer.organizationId, viewer.userId, project.runtimeId)
      : null;

    let cachedGhRepo: Awaited<ReturnType<typeof installationOf>> | undefined;
    const getGhRepo = async () => {
      if (cachedGhRepo === undefined) {
        cachedGhRepo = await installationOf(viewer.organizationId, project);
      }

      return cachedGhRepo;
    };

    if (runner && project.directory) {
      try {
        const result = (await runner.call(
          "git.commits",
          {
            folder: project.directory,
            page: query.page,
            limit: query.limit,
            branch: query.branch,
            search: query.search,
            author: query.author,
            path: query.path,
          },
          SNAPSHOT_TIMEOUT_MS,
        )) as GitCommitsResult;

        if (result.isRepo) {
          return { commits: result.commits, hasMore: result.hasMore };
        }
      } catch (error) {
        if (!UNKNOWN_CALL_RE.test(describeError(error))) {
          if (!(await getGhRepo())) throw new UnprocessableError(describeError(error));
        }
      }
    }

    const ghRepo = await getGhRepo();

    if (!ghRepo) return { commits: [], hasMore: false };

    const defaultBranch = project.defaultBranch ?? "main";
    const trimmedSearch = query.search?.trim() ?? "";

    if (trimmedSearch && HEX_SHA_RE.test(trimmedSearch)) {
      const exact = await github
        .commit(ghRepo.installationId, ghRepo.repo, trimmedSearch)
        .catch(() => null);

      if (exact) {
        return {
          commits: [
            {
              sha: exact.sha,
              shortSha: exact.sha.slice(0, 7),
              message: exact.message.split("\n")[0] ?? exact.message,
              body: "",
              author: exact.author,
              authorEmail: null,
              date: exact.date,
              parents: exact.parents,
              refs: [],
              remoteRefs: [],
              tags: [],
            },
          ],
          hasMore: false,
        };
      }
    }

    const ghCommits = await github
      .commits(ghRepo.installationId, ghRepo.repo, query.page ?? 1, defaultBranch, {
        branch: query.branch,
        author: query.author,
        path: query.path,
      })
      .catch(() => null);

    if (!ghCommits) return { commits: [], hasMore: false };

    const needle = trimmedSearch.toLowerCase();
    const commits: GitCommitEntry[] = ghCommits.commits.flatMap((c) => {
      if (
        needle &&
        !c.message.toLowerCase().includes(needle) &&
        !c.sha.toLowerCase().startsWith(needle) &&
        !(c.author ?? "").toLowerCase().includes(needle)
      ) {
        return [];
      }

      return [
        {
          sha: c.sha,
          shortSha: c.sha.slice(0, 7),
          message: c.message,
          body: "",
          author: c.author,
          authorEmail: null,
          date: c.date,
          parents: c.parents,
          refs: c.refs,
          remoteRefs: [],
          tags: c.tags,
        },
      ];
    });

    return { commits, hasMore: ghCommits.hasMore };
  }

  return {
    queue(viewer: Viewer): Promise<GitCenterQueueResponse> {
      const key = JSON.stringify([viewer.organizationId, viewer.userId]);
      return coalesce(inFlightQueues, key, () => buildQueue(viewer));
    },

    overview(viewer: Viewer, projectId: string): Promise<GitCenterOverview> {
      const key = JSON.stringify([viewer.organizationId, viewer.userId, projectId]);
      return coalesce(inFlightOverviews, key, () => buildOverview(viewer, projectId));
    },

    commits(
      viewer: Viewer,
      projectId: string,
      query: CommitsQuery,
    ): Promise<GitCenterCommitsResponse> {
      const key = JSON.stringify([
        viewer.organizationId,
        viewer.userId,
        projectId,
        query.page ?? 1,
        query.limit ?? null,
        query.branch ?? null,
        query.search ?? null,
        query.author ?? null,
        query.path ?? null,
      ]);
      return coalesce(inFlightCommits, key, () => buildCommits(viewer, projectId, query));
    },

    async commitDiff(
      viewer: Viewer,
      projectId: string,
      sha: string,
    ): Promise<GitCenterCommitDetail> {
      const project = await requireProject(viewer.organizationId, projectId);
      const runner = project.directory
        ? await canUseProjectRuntime(viewer.organizationId, viewer.userId, project.runtimeId)
        : null;

      if (runner && project.directory) {
        try {
          return (await runner.call(
            "git.commitDiff",
            { folder: project.directory, sha },
            SNAPSHOT_TIMEOUT_MS,
          )) as GitCommitDiffResult;
        } catch (error) {
          if (!UNKNOWN_CALL_RE.test(describeError(error))) {
            const ghRepo = await installationOf(viewer.organizationId, project);

            if (!ghRepo) throw new UnprocessableError(describeError(error));
          }
        }
      }

      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const detail = await github.commit(ghRepo.installationId, ghRepo.repo, sha);

      if (!detail) throw new NotFoundError("Commit not found");

      return {
        sha: detail.sha,
        message: detail.message,
        body: "",
        author: detail.author,
        authorEmail: null,
        date: detail.date,
        parents: detail.parents,
        patch: patchFromGithubFiles(detail.files),
        truncated: detail.filesTruncated,
        additions: detail.additions,
        deletions: detail.deletions,
        filesChanged: detail.files.length,
        url: detail.url,
      };
    },

    async workspace(
      viewer: Viewer,
      projectId: string,
      query: WorkspaceQuery,
    ): Promise<GitCenterWorkspaceResponse> {
      const project = await requireProject(viewer.organizationId, projectId);

      if (query.threadId) {
        const thread = await threadsService.readable(viewer, query.threadId);

        if (thread.projectId !== project.id) throw new NotFoundError("Thread not in this project");

        const runner = await canUseProjectRuntime(
          viewer.organizationId,
          viewer.userId,
          thread.runtimeId,
        );

        if (!runner) throw new UnavailableError("The thread's computer is offline");

        const status = (await runner.call(
          "git.workspaceStatus",
          {
            target: { kind: "thread", threadId: thread.id },
            filePath: query.filePath,
            staged: query.staged,
          },
          SNAPSHOT_TIMEOUT_MS,
        )) as GitWorkspaceStatusResult;

        const running = runs.isRunning(thread.id);
        const canMutate =
          !running && (thread.createdBy === viewer.userId || isDriving(thread.drivingUntil));

        return {
          target: { kind: "thread", threadId: thread.id, title: thread.title },
          running,
          canMutate,
          ...status,
        };
      }

      if (!project.directory) {
        throw new UnprocessableError("This project does not have a local folder checkout");
      }

      const runner = await canUseProjectRuntime(
        viewer.organizationId,
        viewer.userId,
        project.runtimeId,
      );

      if (!runner) throw new UnavailableError("The project's computer is offline");

      const status = (await runner.call(
        "git.workspaceStatus",
        {
          target: { kind: "project", folder: project.directory },
          filePath: query.filePath,
          staged: query.staged,
        },
        SNAPSHOT_TIMEOUT_MS,
      )) as GitWorkspaceStatusResult;

      return {
        target: { kind: "project" },
        running: false,
        canMutate: true,
        ...status,
      };
    },

    async action(viewer: Viewer, projectId: string, body: GitActionBody): Promise<GitActionResult> {
      const project = await requireProject(viewer.organizationId, projectId);
      let runtimeId = project.runtimeId;
      let target: GitWorkspaceTarget;

      if (body.target.kind === "thread") {
        const thread = await requireDrivableProjectThread(
          viewer,
          project.id,
          body.target.threadId,
          "Only the thread owner or an active driver can run git actions",
        );

        if (runs.isRunning(thread.id)) {
          throw new ConflictError("Stop the active run before modifying this thread's workspace");
        }

        runtimeId = thread.runtimeId;
        target = { kind: "thread", threadId: thread.id };
      } else {
        if (!project.directory) {
          throw new UnprocessableError("This project has no local folder checkout on a runner");
        }

        target = { kind: "project", folder: project.directory };
      }

      const runner = await canUseProjectRuntime(viewer.organizationId, viewer.userId, runtimeId);

      if (!runner) throw new UnavailableError("The computer is offline");

      const userGrant = await githubUserTokenService.use(viewer.userId).catch(() => null);
      const auth = userGrant
        ? {
            token: userGrant.token,
            login: userGrant.identity.login,
            name: userGrant.identity.name,
          }
        : undefined;

      try {
        return (await runner.call(
          "git.action",
          { target, action: body.action, auth },
          ACTION_TIMEOUT_MS,
        )) as GitActionResult;
      } catch (error) {
        const reason = describeError(error);

        if (UNKNOWN_CALL_RE.test(reason)) {
          throw new ConflictError("Update this computer's runner to use Git Center actions");
        }

        throw new UnprocessableError(reason);
      }
    },

    async pullDetail(
      viewer: Viewer,
      projectId: string,
      number: number,
    ): Promise<GitCenterPullDetailResponse> {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const [pull, unresolvedComments, comments, userToken] = await Promise.all([
        github.pull(ghRepo.installationId, ghRepo.repo, number),
        github.unresolvedReviewComments(ghRepo.installationId, ghRepo.repo, number).catch(() => []),
        github.pullComments(ghRepo.installationId, ghRepo.repo, number).catch(() => []),
        githubUserTokenService.use(viewer.userId).catch(() => null),
      ]);

      if (!pull) throw new NotFoundError(`Pull request #${number} not found`);

      const linked = await threadsService.findForPull(viewer, project.id, pull.number, pull.head);
      const thread: GitCenterPullThreadLink | null = linked
        ? {
            id: linked.id,
            title: linked.title,
            running: runs.isRunning(linked.id),
            canMutate: linked.createdBy === viewer.userId || isDriving(linked.drivingUntil),
          }
        : null;

      return {
        pull,
        unresolvedComments,
        comments,
        githubConnected: userToken !== null,
        thread,
      };
    },

    async checkLogs(
      viewer: Viewer,
      projectId: string,
      checkRunId: number,
    ): Promise<GitCenterCheckLogResponse> {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const userGrant = await githubUserTokenService.use(viewer.userId).catch(() => null);
      const token = userGrant?.token ?? (await github.pullQueueToken(ghRepo.installationId)).token;
      try {
        return await github.checkRunLogs(token, ghRepo.repo, checkRunId);
      } catch (error) {
        if (error instanceof GithubApiError && error.status === 403) {
          return {
            checkRunId,
            name: `Check #${checkRunId}`,
            summary: null,
            text: null,
            logs: null,
            url: null,
            scopeRequired: true,
          };
        }

        throw error;
      }
    },

    async createPull(viewer: Viewer, projectId: string, body: CreatePullBody) {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const grant = await requireUserGithubToken(viewer.userId);
      try {
        return await github.createPull(grant.token, ghRepo.repo, body);
      } catch (error) {
        mapGithubWriteError(error);
      }
    },

    async reviewPull(viewer: Viewer, projectId: string, number: number, body: ReviewPullBody) {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const grant = await requireUserGithubToken(viewer.userId);
      try {
        return await github.reviewPull(grant.token, ghRepo.repo, number, body);
      } catch (error) {
        mapGithubWriteError(error);
      }
    },

    async mergePull(viewer: Viewer, projectId: string, number: number, body: MergePullBody) {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const grant = await requireUserGithubToken(viewer.userId);
      try {
        return await github.mergePull(grant.token, ghRepo.repo, number, body);
      } catch (error) {
        mapGithubWriteError(error);
      }
    },

    async updatePullBranch(viewer: Viewer, projectId: string, number: number) {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const grant = await requireUserGithubToken(viewer.userId);
      try {
        return await github.updatePullBranch(grant.token, ghRepo.repo, number);
      } catch (error) {
        mapGithubWriteError(error);
      }
    },

    async updatePullState(
      viewer: Viewer,
      projectId: string,
      number: number,
      body: UpdatePullStateBody,
    ) {
      const project = await requireProject(viewer.organizationId, projectId);
      const ghRepo = await requireGithubRepo(viewer.organizationId, project);
      const grant = await requireUserGithubToken(viewer.userId);
      try {
        return await github.updatePullState(grant.token, ghRepo.repo, number, body.state);
      } catch (error) {
        mapGithubWriteError(error);
      }
    },

    async handoff(
      viewer: Viewer,
      projectId: string,
      body: HandoffBody,
    ): Promise<GitCenterHandoffResult> {
      const project = await requireProject(viewer.organizationId, projectId);

      if (body.kind === "resolve_conflicts") {
        const thread = await requireDrivableProjectThread(
          viewer,
          project.id,
          body.threadId,
          "Only the thread owner or an active driver can hand off conflict resolution",
        );

        if (runs.isRunning(thread.id)) {
          throw new ConflictError("Stop the active run before handing off conflict resolution");
        }

        const prompt = [
          `Resolve the active git ${body.operation} conflicts in this workspace.`,
          `Conflicted files:\n${body.files.map((f) => `- ${f}`).join("\n")}`,
          "Inspect each conflict carefully, keep the intended changes from both sides, stage the resolved files, and verify the repo builds and tests cleanly.",
        ].join("\n\n");
        await messages.send(viewer.organizationId, viewer.userId, thread.id, { prompt });
        return { threadId: thread.id, created: false };
      }

      if (body.kind === "ship_thread") {
        const thread = await requireDrivableProjectThread(
          viewer,
          project.id,
          body.threadId,
          "Only the thread owner or an active driver can ship a thread",
        );

        if (runs.isRunning(thread.id)) {
          throw new ConflictError("Wait for the active run to finish before shipping");
        }

        const prompt =
          "Review the uncommitted and unpushed changes in this workspace, run the relevant checks, commit cleanly, push the branch, and open or update the GitHub pull request.";
        await messages.send(viewer.organizationId, viewer.userId, thread.id, { prompt });
        return { threadId: thread.id, created: false };
      }

      if (body.kind === "fix_ci") {
        let checkName = body.checkName;
        let logSnippet = body.logSnippet;
        let pull: ThreadPullRequest | undefined;

        if (!checkName) {
          const ghRepo = await installationOf(viewer.organizationId, project);

          if (ghRepo) {
            const detail = await github
              .pull(ghRepo.installationId, ghRepo.repo, body.pullNumber)
              .catch(() => null);

            if (detail) pull = pullRecordFromDetail(detail, body.branch);

            const failed = detail?.checks.runs.filter((r) => r.state === "failure") ?? [];

            if (failed.length > 0) {
              checkName = failed.map((r) => r.name).join(", ");

              if (!logSnippet) {
                const userGrant = await githubUserTokenService.use(viewer.userId).catch(() => null);
                const token =
                  userGrant?.token ??
                  (await github.pullQueueToken(ghRepo.installationId).catch(() => null))?.token;
                const inspected = failed.slice(0, 3);
                const perCheck = Math.floor(5_400 / inspected.length);
                const snippets = await Promise.all(
                  inspected.map(async (run) => {
                    const logs =
                      token && run.id
                        ? await github.checkRunLogs(token, ghRepo.repo, run.id).catch(() => null)
                        : null;
                    const text = logs?.logs ?? logs?.text ?? run.summary ?? "";
                    const clipped = text ? text.slice(-perCheck) : "(no log output available)";
                    return `=== Check: ${run.name} ===\n${clipped}`;
                  }),
                );

                if (failed.length > inspected.length) {
                  snippets.push(
                    `[${failed.length - inspected.length} more failed check(s) not fetched: ${failed
                      .slice(inspected.length)
                      .map((r) => r.name)
                      .join(", ")}]`,
                  );
                }

                logSnippet = snippets.join("\n\n");
              }
            }
          }
        }

        const label = checkName ?? "failing CI checks";
        const prompt = [
          `Fix the failing CI check "${label}" on PR #${body.pullNumber} (branch \`${body.branch}\`).`,
          "Ensure you are on the PR branch, reproduce the failure locally, fix the root cause, verify checks pass, and push the fix.",
          logSnippet ? `Failure output:\n\`\`\`\n${logSnippet.slice(-6000)}\n\`\`\`` : "",
        ]
          .filter(Boolean)
          .join("\n\n");

        return dispatchToPullThread(viewer, project, {
          pullNumber: body.pullNumber,
          branch: body.branch,
          title: `Fix CI: ${label} (#${body.pullNumber})`,
          prompt,
          runtimeId: body.runtimeId,
          pull,
        });
      }

      if (body.kind === "address_reviews") {
        const ghRepo = await requireGithubRepo(viewer.organizationId, project);
        const comments = await github
          .unresolvedReviewComments(ghRepo.installationId, ghRepo.repo, body.pullNumber)
          .catch(() => []);
        const formatted = comments
          .slice(0, 25)
          .map(
            (c, index) =>
              `${index + 1}. \`${c.path}\` (${c.author ?? "reviewer"}${c.outdated ? ", outdated" : ""}): ${c.text}`,
          )
          .join("\n");
        const remainingNote =
          comments.length > 25
            ? `\n[${comments.length - 25} more unresolved comment(s) not shown; inspect with gh pr view]`
            : "";
        const prompt = [
          `Address the unresolved review feedback on PR #${body.pullNumber} (branch \`${body.branch}\`).`,
          formatted
            ? `Unresolved review comments:\n${formatted}${remainingNote}`
            : "Inspect the review comments on this pull request.",
          "Make the requested changes cleanly, run verification checks, and push updated commits to the PR branch.",
        ].join("\n\n");

        return dispatchToPullThread(viewer, project, {
          pullNumber: body.pullNumber,
          branch: body.branch,
          title: `Address reviews (#${body.pullNumber})`,
          prompt,
          runtimeId: body.runtimeId,
        });
      }

      if (body.kind === "resolve_pr_conflicts") {
        const prompt = [
          `Resolve the merge conflicts on PR #${body.pullNumber} between branch \`${body.branch}\` and base \`${body.base}\`.`,
          `Fetch latest \`origin/${body.base}\`, update \`${body.branch}\`, resolve all conflicts preserving intended changes from both sides, verify tests pass, and push the updated branch.`,
        ].join("\n\n");

        return dispatchToPullThread(viewer, project, {
          pullNumber: body.pullNumber,
          branch: body.branch,
          title: `Resolve conflicts (#${body.pullNumber})`,
          prompt,
          runtimeId: body.runtimeId,
        });
      }

      const title = `Work from ${body.ref}`;
      const prompt = body.prompt?.trim()
        ? `Start from git ref \`${body.ref}\` (check it out or create a working branch from it first).\n\n${body.prompt.trim()}`
        : `Check out git ref \`${body.ref}\` and summarize the current state and recent changes so we can continue from here.`;
      const runtimeId = await resolveRuntimeForNewThread(viewer, project, body.runtimeId);
      const thread = await threadsService.create(viewer.organizationId, viewer.userId, {
        projectId: project.id,
        title: title.slice(0, 120),
        runtimeId,
      });

      await messages.send(viewer.organizationId, viewer.userId, thread.id, { prompt });
      return { threadId: thread.id, created: true };
    },
  };
}
