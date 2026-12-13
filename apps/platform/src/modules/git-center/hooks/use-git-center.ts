import { useNavigate } from "@tanstack/react-router";
import { useAtom } from "jotai";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";

import type { GitActionPayload, GitCommitEntry } from "@aven/protocol/types";
import { toast } from "@aven/ui/toast";
import { api, attempt, errorMessage, postJson } from "@/lib/api";
import { useNewThreadComputer } from "@/modules/threads/hooks/use-new-thread-computer";

import {
  gitCommitFiltersByProjectAtom,
  gitInspectorByProjectAtom,
  gitOverviewsAtom,
  gitTargetByProjectAtom,
  gitViewByProjectAtom,
} from "../atoms/git-center-atoms";
import type {
  GitCenterActionResult,
  GitCenterCommitDetail,
  GitCenterCommitFilters,
  GitCenterCommitsResponse,
  GitCenterHandoffInput,
  GitCenterHandoffResult,
  GitCenterInspector,
  GitCenterOverview,
  GitCenterPullItem,
  GitCenterTarget,
  GitCenterView,
  GitCenterWorkspaceResponse,
} from "../types";

const EMPTY_FILTERS: GitCenterCommitFilters = {
  search: "",
  branch: null,
};

const DEFAULT_TARGET: GitCenterTarget = { kind: "project" };
const DEFAULT_INSPECTOR: GitCenterInspector = { kind: "wip" };
const FOCUS_COOLDOWN_MS = 30_000;
const SEARCH_DEBOUNCE_MS = 300;
const MAX_LOG_SNIPPET_CHARS = 12_000;

function commitsUrl(projectId: string, filters: GitCenterCommitFilters, page: number) {
  const params = new URLSearchParams();

  if (page > 1) params.set("page", String(page));

  if (filters.branch) params.set("branch", filters.branch);

  if (filters.search.trim()) params.set("search", filters.search.trim());

  const qs = params.toString();
  return `/git-center/projects/${projectId}/commits${qs ? `?${qs}` : ""}`;
}

export function isGitCenterView(value: unknown): value is GitCenterView {
  return value === "pulls" || value === "unshipped" || value === "history";
}

export function useGitCenter(projectId: string) {
  const navigate = useNavigate();
  const computer = useNewThreadComputer();
  const [overviews, setOverviews] = useAtom(gitOverviewsAtom);
  const [views, setViews] = useAtom(gitViewByProjectAtom);
  const [targets, setTargets] = useAtom(gitTargetByProjectAtom);
  const [inspectors, setInspectors] = useAtom(gitInspectorByProjectAtom);
  const [filtersMap, setFiltersMap] = useAtom(gitCommitFiltersByProjectAtom);

  const overview = overviews[projectId] ?? null;
  const rawSaved = views !== null && typeof views === "object" ? views[projectId] : undefined;
  const savedView = isGitCenterView(rawSaved) ? rawSaved : undefined;
  const hasSavedView = savedView !== undefined;
  const view: GitCenterView = savedView ?? "pulls";
  const target = targets[projectId] ?? DEFAULT_TARGET;
  const inspector = inspectors[projectId] ?? DEFAULT_INSPECTOR;
  const filters = filtersMap[projectId] ?? EMPTY_FILTERS;

  const [loading, setLoading] = useState(!overview);
  const [refreshing, setRefreshing] = useState(false);
  const [errorState, setErrorState] = useState<{ projectId: string; message: string } | null>(null);
  const [busyAction, setBusyAction] = useState<string | null>(null);

  const [commits, setCommits] = useState<GitCommitEntry[]>([]);
  const [commitsHasMore, setCommitsHasMore] = useState(false);
  const [commitsLoading, setCommitsLoading] = useState(false);
  const [loadingMoreCommits, setLoadingMoreCommits] = useState(false);
  const [commitsPage, setCommitsPage] = useState(1);

  const [workspace, setWorkspace] = useState<GitCenterWorkspaceResponse | null>(null);
  const [workspaceLoading, setWorkspaceLoading] = useState(false);
  const [selectedFile, setSelectedFile] = useState<{ path: string; staged: boolean } | null>(null);

  const [commitDetail, setCommitDetail] = useState<GitCenterCommitDetail | null>(null);
  const [commitLoading, setCommitLoading] = useState(false);

  const [debouncedSearchState, setDebouncedSearchState] = useState<{
    projectId: string;
    value: string;
  }>({ projectId, value: filters.search });

  useEffect(() => {
    const timer = window.setTimeout(() => {
      setDebouncedSearchState({ projectId, value: filters.search });
    }, SEARCH_DEBOUNCE_MS);
    return () => window.clearTimeout(timer);
  }, [filters.search, projectId]);

  const activeDebouncedSearch =
    debouncedSearchState.projectId === projectId ? debouncedSearchState.value : filters.search;

  const effectiveFilters = useMemo(
    () => ({ search: activeDebouncedSearch, branch: filters.branch }),
    [activeDebouncedSearch, filters.branch],
  );

  const error = errorState?.projectId === projectId ? errorState.message : null;
  const isInitialLoading = !overview && error === null;

  const hasOverviewRef = useRef(overview !== null);
  hasOverviewRef.current = overview !== null;
  const lastFetchedRef = useRef(0);
  const overviewSeqRef = useRef(0);
  const overviewAbortRef = useRef<AbortController | null>(null);
  const commitsSeqRef = useRef(0);
  const commitsAbortRef = useRef<AbortController | null>(null);
  const workspaceSeqRef = useRef(0);
  const workspaceAbortRef = useRef<AbortController | null>(null);

  const setView = useCallback(
    (next: GitCenterView) => {
      setViews((prev) => {
        const base = prev !== null && typeof prev === "object" ? prev : {};
        return { ...base, [projectId]: next };
      });
    },
    [projectId, setViews],
  );

  const setTarget = useCallback(
    (next: GitCenterTarget) => {
      setTargets((prev) => ({ ...prev, [projectId]: next }));
      setSelectedFile(null);
    },
    [projectId, setTargets],
  );

  const setInspector = useCallback(
    (next: GitCenterInspector) => {
      setInspectors((prev) => ({ ...prev, [projectId]: next }));
    },
    [projectId, setInspectors],
  );

  const setFilters = useCallback(
    (
      updater: GitCenterCommitFilters | ((prev: GitCenterCommitFilters) => GitCenterCommitFilters),
    ) => {
      setFiltersMap((prev) => {
        const current = prev[projectId] ?? EMPTY_FILTERS;
        const next = typeof updater === "function" ? updater(current) : updater;
        return { ...prev, [projectId]: next };
      });
    },
    [projectId, setFiltersMap],
  );

  const fetchOverview = useCallback(
    async (opts?: { silent?: boolean }) => {
      overviewAbortRef.current?.abort();
      const controller = new AbortController();
      overviewAbortRef.current = controller;
      const seq = ++overviewSeqRef.current;

      if (opts?.silent) {
        setRefreshing(true);
      } else {
        setLoading((prev) => prev || !hasOverviewRef.current);
        setRefreshing(true);
      }

      try {
        const data = await api<GitCenterOverview>(`/git-center/projects/${projectId}/overview`, {
          signal: controller.signal,
        });

        if (overviewSeqRef.current !== seq || controller.signal.aborted) return;

        lastFetchedRef.current = Date.now();
        setErrorState(null);
        setOverviews((prev) => ({ ...prev, [projectId]: data }));
      } catch (failure) {
        if (overviewSeqRef.current !== seq || controller.signal.aborted) return;

        setErrorState({ projectId, message: errorMessage(failure) });
      } finally {
        if (overviewSeqRef.current === seq) {
          setLoading(false);
          setRefreshing(false);
        }
      }
    },
    [projectId, setOverviews],
  );

  const fetchCommits = useCallback(
    async (opts?: { nextPage?: number }) => {
      commitsAbortRef.current?.abort();
      const controller = new AbortController();
      commitsAbortRef.current = controller;
      const seq = ++commitsSeqRef.current;
      const targetPage = opts?.nextPage ?? 1;

      if (targetPage > 1) setLoadingMoreCommits(true);
      else setCommitsLoading(true);

      try {
        const data = await api<GitCenterCommitsResponse>(
          commitsUrl(projectId, effectiveFilters, targetPage),
          { signal: controller.signal },
        );

        if (commitsSeqRef.current !== seq || controller.signal.aborted) return;

        setCommitsPage(targetPage);
        setCommitsHasMore(data.hasMore);
        setCommits((prev) => {
          if (targetPage === 1) return data.commits;

          const seen = new Set(prev.map((c) => c.sha));
          const appended = data.commits.filter((c) => !seen.has(c.sha));
          return [...prev, ...appended];
        });
      } catch (failure) {
        if (commitsSeqRef.current !== seq || controller.signal.aborted) return;

        toast.add({
          title: "Could not load commit history",
          description: errorMessage(failure),
          type: "error",
        });
      } finally {
        if (commitsSeqRef.current === seq) {
          setCommitsLoading(false);
          setLoadingMoreCommits(false);
        }
      }
    },
    [effectiveFilters, projectId],
  );

  const fetchWorkspace = useCallback(
    async (file?: { path: string; staged: boolean } | null) => {
      workspaceAbortRef.current?.abort();

      const canLoadWorkspace = target.kind === "thread" ? true : overview?.mode === "live";

      if (!canLoadWorkspace) {
        setWorkspace(null);
        setWorkspaceLoading(false);
        return;
      }

      const controller = new AbortController();
      workspaceAbortRef.current = controller;
      const seq = ++workspaceSeqRef.current;
      setWorkspaceLoading(true);
      try {
        const params = new URLSearchParams();

        if (target.kind === "thread") params.set("threadId", target.threadId);

        const activeFile = file === undefined ? selectedFile : file;

        if (activeFile) {
          params.set("filePath", activeFile.path);
          params.set("staged", activeFile.staged ? "1" : "0");
        }

        const qs = params.toString();
        const data = await api<GitCenterWorkspaceResponse>(
          `/git-center/projects/${projectId}/workspace${qs ? `?${qs}` : ""}`,
          { signal: controller.signal },
        );

        if (workspaceSeqRef.current !== seq || controller.signal.aborted) return;

        setWorkspace(data);
      } catch {
        if (workspaceSeqRef.current !== seq || controller.signal.aborted) return;

        setWorkspace(null);
      } finally {
        if (workspaceSeqRef.current === seq) setWorkspaceLoading(false);
      }
    },
    [overview?.mode, projectId, selectedFile, target],
  );

  useEffect(() => {
    setErrorState(null);
    setCommits([]);
    setCommitsHasMore(false);
    setCommitsPage(1);
    setWorkspace(null);
    setSelectedFile(null);
    setCommitDetail(null);
    void fetchOverview();
    return () => {
      overviewAbortRef.current?.abort();
      commitsAbortRef.current?.abort();
      workspaceAbortRef.current?.abort();
    };
  }, [fetchOverview, projectId]);

  useEffect(() => {
    if (view !== "history") return;

    void fetchCommits({ nextPage: 1 });
    return () => {
      commitsAbortRef.current?.abort();
    };
  }, [fetchCommits, view]);

  const anyThreadRunning = overview?.threads.some((t) => t.running) ?? false;

  useEffect(() => {
    if (!anyThreadRunning) return;

    const timer = window.setInterval(() => {
      void fetchOverview({ silent: true });
    }, 8000);
    return () => window.clearInterval(timer);
  }, [anyThreadRunning, fetchOverview]);

  useEffect(() => {
    const onFocus = () => {
      if (Date.now() - lastFetchedRef.current < FOCUS_COOLDOWN_MS) return;

      void fetchOverview({ silent: true });
    };
    window.addEventListener("focus", onFocus);
    return () => window.removeEventListener("focus", onFocus);
  }, [fetchOverview]);

  useEffect(() => {
    if (inspector.kind !== "wip") {
      workspaceAbortRef.current?.abort();
      return;
    }

    void fetchWorkspace();
    return () => {
      workspaceAbortRef.current?.abort();
    };
  }, [fetchWorkspace, inspector.kind]);

  useEffect(() => {
    if (inspector.kind !== "commit") {
      setCommitDetail(null);
      return;
    }

    const controller = new AbortController();
    let alive = true;
    setCommitLoading(true);
    void api<GitCenterCommitDetail>(`/git-center/projects/${projectId}/commits/${inspector.sha}`, {
      signal: controller.signal,
    })
      .then((data) => {
        if (alive && !controller.signal.aborted) setCommitDetail(data);
      })
      .catch((failure) => {
        if (alive && !controller.signal.aborted) {
          toast.add({
            title: "Could not load commit",
            description: errorMessage(failure),
            type: "error",
          });
        }
      })
      .finally(() => {
        if (alive) setCommitLoading(false);
      });
    return () => {
      alive = false;
      controller.abort();
    };
  }, [inspector, projectId]);

  const runAction = useCallback(
    async (action: GitActionPayload, overrideTarget?: GitCenterTarget) => {
      const effectiveTarget = overrideTarget ?? target;
      setBusyAction(action.op);
      try {
        const result = await attempt("Git action failed", () =>
          postJson<GitCenterActionResult>(`/git-center/projects/${projectId}/actions`, {
            target: effectiveTarget,
            action,
          }),
        );

        if (!result) return null;

        if (!result.ok && result.conflicts) {
          toast.add({
            title: "Merge conflicts detected",
            description: result.summary,
            type: "warning",
          });
          setTarget(effectiveTarget);
          setInspector({ kind: "wip" });
        } else {
          toast.add({ title: result.summary, type: "success" });
        }

        await fetchOverview({ silent: true });

        if (inspector.kind === "wip") await fetchWorkspace();

        if (view === "history") await fetchCommits({ nextPage: 1 });

        return result;
      } finally {
        setBusyAction(null);
      }
    },
    [
      fetchCommits,
      fetchOverview,
      fetchWorkspace,
      inspector.kind,
      projectId,
      setInspector,
      setTarget,
      target,
      view,
    ],
  );

  const quickMergePull = useCallback(
    async (pull: GitCenterPullItem) => {
      setBusyAction(`${projectId}#${pull.number}`);
      try {
        const res = await attempt("Could not merge pull request", () =>
          postJson<{ merged: boolean; queued: boolean; message: string }>(
            `/git-center/projects/${projectId}/pulls/${pull.number}/merge`,
            { method: "squash" },
          ),
        );

        if (!res) return false;

        toast.add({ title: res.message, type: "success" });
        await fetchOverview({ silent: true });
        return true;
      } finally {
        setBusyAction(null);
      }
    },
    [fetchOverview, projectId],
  );

  const quickUpdatePullBranch = useCallback(
    async (pull: GitCenterPullItem) => {
      setBusyAction(`${projectId}#${pull.number}`);
      try {
        const res = await attempt("Could not update branch", () =>
          postJson<{ message: string }>(
            `/git-center/projects/${projectId}/pulls/${pull.number}/update-branch`,
            {},
          ),
        );

        if (!res) return false;

        toast.add({ title: res.message, type: "success" });
        await fetchOverview({ silent: true });
        return true;
      } finally {
        setBusyAction(null);
      }
    },
    [fetchOverview, projectId],
  );

  const handoff = useCallback(
    async (input: GitCenterHandoffInput, busyId?: string) => {
      setBusyAction(busyId ?? "handoff");
      try {
        const sanitized =
          input.kind === "fix_ci" &&
          input.logSnippet &&
          input.logSnippet.length > MAX_LOG_SNIPPET_CHARS
            ? { ...input, logSnippet: input.logSnippet.slice(-MAX_LOG_SNIPPET_CHARS) }
            : input;
        const canSelectRuntime =
          sanitized.kind !== "resolve_conflicts" && sanitized.kind !== "ship_thread";
        const runtimeId =
          canSelectRuntime && !overview?.project.directory
            ? (sanitized.runtimeId ?? computer.runtimeId)
            : undefined;
        const body = runtimeId ? { ...sanitized, runtimeId } : sanitized;
        const result = await attempt("Could not hand off to agent", () =>
          postJson<GitCenterHandoffResult>(`/git-center/projects/${projectId}/handoff`, body),
        );

        if (!result) return null;

        toast.add({
          title: result.created ? "Started agent thread" : "Sent task to thread",
          type: "success",
        });
        await navigate({ to: "/threads/$threadId", params: { threadId: result.threadId } });
        return result;
      } finally {
        setBusyAction(null);
      }
    },
    [computer.runtimeId, navigate, overview?.project.directory, projectId],
  );

  const copySha = useCallback((sha: string) => {
    void navigator.clipboard.writeText(sha);
    toast.add({ title: `Copied ${sha.slice(0, 7)}`, type: "info" });
  }, []);

  const refresh = useCallback(() => {
    void fetchOverview({ silent: true });

    if (view === "history") void fetchCommits({ nextPage: 1 });
  }, [fetchCommits, fetchOverview, view]);

  const loadMoreCommits = useCallback(() => {
    void fetchCommits({ nextPage: commitsPage + 1 });
  }, [commitsPage, fetchCommits]);

  return {
    overview,
    hasSavedView,
    loading: loading || isInitialLoading,
    refreshing,
    error,
    busyAction,
    view,
    setView,
    target,
    setTarget,
    inspector,
    setInspector,
    filters,
    setFilters,
    commits,
    commitsHasMore,
    commitsLoading,
    loadingMoreCommits,
    loadMoreCommits,
    workspace,
    workspaceLoading,
    selectedFile,
    setSelectedFile,
    commitDetail,
    commitLoading,
    refresh,
    runAction,
    quickMergePull,
    quickUpdatePullBranch,
    handoff,
    copySha,
  };
}
