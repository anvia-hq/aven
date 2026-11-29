import { layoutGraph } from "@aven/protocol/commit-graph";
import type { GitCommitEntry, GitWipSummary } from "@aven/protocol/types";

import type {
  GitCenterOverview,
  GitCenterPullItem,
  GitCenterTarget,
  GitHygieneSummary,
  GraphDisplayRow,
  PullPrimaryAction,
  PullTriageBucket,
} from "./types";

export function wipTotalFiles(wip: GitWipSummary) {
  return wip.staged + wip.unstaged + wip.untracked + wip.conflicted;
}

export function isWipDirty(wip: GitWipSummary) {
  return wipTotalFiles(wip) > 0;
}

export function classifyPull(pull: GitCenterPullItem): {
  bucket: PullTriageBucket;
  action: PullPrimaryAction;
} {
  if (pull.status === "draft") {
    return { bucket: "draft", action: null };
  }

  if (pull.mergeState === "conflicting") {
    return { bucket: "attention", action: "resolve_conflicts" };
  }

  if (pull.checksState === "failure") {
    return { bucket: "attention", action: "fix_ci" };
  }

  if (pull.reviewDecision === "changes_requested" || pull.unresolvedThreads > 0) {
    return { bucket: "attention", action: "address_reviews" };
  }

  if (pull.thread?.running || pull.checksState === "pending") {
    return { bucket: "running", action: null };
  }

  if (pull.mergeState === "behind") {
    return { bucket: "attention", action: "update_branch" };
  }

  if (pull.mergeState === "blocked" || pull.reviewDecision === "review_required") {
    return { bucket: "attention", action: null };
  }

  return { bucket: "ready", action: "merge" };
}

export function isUnshippedThread(thread: GitCenterOverview["threads"][number]): boolean {
  const hasOpenPr = thread.pullRequests.some((pr) => pr.state === "open");
  return isWipDirty(thread.wip) || thread.conflicts !== null || (thread.ahead > 0 && !hasOpenPr);
}

export function countUnshippedItems(overview: GitCenterOverview): number {
  let count = 0;

  if (
    overview.mode === "live" &&
    (isWipDirty(overview.wip) || overview.conflicts !== null || overview.ahead > 0)
  ) {
    count += 1;
  }

  for (const thread of overview.threads) {
    if (isUnshippedThread(thread)) count += 1;
  }

  return count;
}

export function buildGraphRows(
  overview: GitCenterOverview,
  commits: readonly GitCommitEntry[],
): {
  rows: GraphDisplayRow[];
  lanes: number;
} {
  const wipItems: {
    id: string;
    target: GitCenterTarget;
    label: string;
    branch: string | null;
    parentSha: string | null;
    wip: GitWipSummary;
    conflicts: GitCenterOverview["conflicts"];
    running: boolean;
  }[] = [];

  if (overview.mode === "live" && (isWipDirty(overview.wip) || overview.conflicts)) {
    wipItems.push({
      id: "wip:project",
      target: { kind: "project" },
      label: "Working Tree",
      branch: overview.headBranch,
      parentSha: overview.headSha,
      wip: overview.wip,
      conflicts: overview.conflicts,
      running: false,
    });
  }

  for (const thread of overview.threads) {
    if (isWipDirty(thread.wip) || thread.conflicts) {
      wipItems.push({
        id: `wip:thread:${thread.id}`,
        target: { kind: "thread", threadId: thread.id },
        label: thread.title,
        branch: thread.branch,
        parentSha: thread.headSha,
        wip: thread.wip,
        conflicts: thread.conflicts,
        running: thread.running,
      });
    }
  }

  const graphInput = [
    ...wipItems.map((item) => ({
      sha: item.id,
      parents: item.parentSha ? [item.parentSha] : [],
    })),
    ...commits.map((commit) => ({
      sha: commit.sha,
      parents: commit.parents,
    })),
  ];

  const { rows: graphRows, lanes } = layoutGraph(graphInput);
  const threadsBySha = new Map<string, GitCenterOverview["threads"]>();
  const threadsByBranch = new Map<string, GitCenterOverview["threads"]>();

  for (const thread of overview.threads) {
    if (thread.headSha) {
      const list = threadsBySha.get(thread.headSha) ?? [];
      list.push(thread);
      threadsBySha.set(thread.headSha, list);
    } else if (thread.branch) {
      const list = threadsByBranch.get(thread.branch) ?? [];
      list.push(thread);
      threadsByBranch.set(thread.branch, list);
    }
  }

  const pullsBySha = new Map<string, GitCenterPullItem[]>();
  const pullsByBranch = new Map<string, GitCenterPullItem[]>();

  for (const pull of overview.pulls) {
    if (pull.headSha) {
      const list = pullsBySha.get(pull.headSha) ?? [];
      list.push(pull);
      pullsBySha.set(pull.headSha, list);
    }

    if (pull.head) {
      const list = pullsByBranch.get(pull.head) ?? [];
      list.push(pull);
      pullsByBranch.set(pull.head, list);
    }
  }

  const displayRows: GraphDisplayRow[] = [];

  for (let i = 0; i < wipItems.length; i++) {
    const item = wipItems[i]!;
    displayRows.push({
      kind: "wip",
      id: item.id,
      target: item.target,
      label: item.label,
      branch: item.branch,
      wip: item.wip,
      conflicts: item.conflicts,
      running: item.running,
      graph: graphRows[i]!,
    });
  }

  for (let i = 0; i < commits.length; i++) {
    const commit = commits[i]!;
    const graph = graphRows[wipItems.length + i]!;
    const seenThreads = new Set<string>();
    const attachedThreads: GitCenterOverview["threads"] = [];

    for (const t of threadsBySha.get(commit.sha) ?? []) {
      if (!seenThreads.has(t.id)) {
        seenThreads.add(t.id);
        attachedThreads.push(t);
      }
    }

    for (const ref of commit.refs) {
      for (const t of threadsByBranch.get(ref) ?? []) {
        if (!seenThreads.has(t.id)) {
          seenThreads.add(t.id);
          attachedThreads.push(t);
        }
      }
    }

    const seenPulls = new Set<number>();
    const attachedPulls: GitCenterPullItem[] = [];

    for (const p of pullsBySha.get(commit.sha) ?? []) {
      if (!seenPulls.has(p.number)) {
        seenPulls.add(p.number);
        attachedPulls.push(p);
      }
    }

    for (const ref of commit.refs) {
      for (const p of pullsByBranch.get(ref) ?? []) {
        if (!seenPulls.has(p.number)) {
          seenPulls.add(p.number);
          attachedPulls.push(p);
        }
      }
    }

    displayRows.push({
      kind: "commit",
      id: commit.sha,
      commit,
      isHead: commit.sha === overview.headSha,
      threads: attachedThreads,
      pulls: attachedPulls,
      graph,
    });
  }

  return { rows: displayRows, lanes };
}

export function computeHygiene(overview: GitCenterOverview): GitHygieneSummary {
  const activeThreadBranches = new Set(
    overview.threads.flatMap((t) => (t.branch ? [t.branch] : [])),
  );
  const openPullBranches = new Set(overview.pulls.map((p) => p.head));
  const protectedNames = new Set(
    [overview.defaultBranch, overview.headBranch, "main", "master"].filter((name): name is string =>
      Boolean(name),
    ),
  );

  const mergedBranches = overview.branches.filter(
    (b) =>
      b.merged &&
      !b.current &&
      !protectedNames.has(b.name) &&
      !activeThreadBranches.has(b.name) &&
      !openPullBranches.has(b.name),
  );
  const goneBranches = overview.branches.filter(
    (b) =>
      b.gone &&
      !b.merged &&
      !b.current &&
      !protectedNames.has(b.name) &&
      !activeThreadBranches.has(b.name) &&
      !openPullBranches.has(b.name),
  );
  const removableWorktrees = overview.worktrees.filter((w) => !w.isMain && !w.bare);

  return {
    mergedBranches,
    goneBranches,
    removableWorktrees,
    totalCount: mergedBranches.length + goneBranches.length + removableWorktrees.length,
  };
}
