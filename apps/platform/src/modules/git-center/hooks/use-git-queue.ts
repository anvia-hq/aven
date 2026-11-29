import { useNavigate } from "@tanstack/react-router";
import { useAtom } from "jotai";
import { useCallback, useEffect, useRef, useState } from "react";

import { toast } from "@aven/ui/toast";
import { api, attempt, errorMessage, postJson } from "@/lib/api";
import { useNewThreadComputer } from "@/modules/threads/hooks/use-new-thread-computer";

import { gitQueueAtom } from "../atoms/git-center-atoms";
import type {
  GitCenterHandoffInput,
  GitCenterHandoffResult,
  GitCenterPullItem,
  GitCenterQueueResponse,
} from "../types";

const FOCUS_COOLDOWN_MS = 30_000;

export function useGitQueue() {
  const navigate = useNavigate();
  const computer = useNewThreadComputer();
  const [queue, setQueue] = useAtom(gitQueueAtom);
  const [loading, setLoading] = useState(queue === null);
  const [refreshing, setRefreshing] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busyKey, setBusyKey] = useState<string | null>(null);

  const hasDataRef = useRef(queue !== null);
  hasDataRef.current = queue !== null;
  const lastFetchedRef = useRef(0);
  const seqRef = useRef(0);
  const abortRef = useRef<AbortController | null>(null);

  const fetchQueue = useCallback(
    async (opts?: { silent?: boolean }) => {
      abortRef.current?.abort();
      const controller = new AbortController();
      abortRef.current = controller;
      const seq = ++seqRef.current;

      if (opts?.silent) {
        setRefreshing(true);
      } else {
        setLoading((prev) => prev || !hasDataRef.current);
        setRefreshing(true);
      }

      try {
        const data = await api<GitCenterQueueResponse>("/git-center/pulls", {
          signal: controller.signal,
        });

        if (seqRef.current !== seq || controller.signal.aborted) return;

        lastFetchedRef.current = Date.now();
        setError(null);
        setQueue(data);
      } catch (failure) {
        if (seqRef.current !== seq || controller.signal.aborted) return;

        setError(errorMessage(failure));
      } finally {
        if (seqRef.current === seq) {
          setLoading(false);
          setRefreshing(false);
        }
      }
    },
    [setQueue],
  );

  useEffect(() => {
    void fetchQueue();
    return () => {
      abortRef.current?.abort();
    };
  }, [fetchQueue]);

  const anyRunning = queue?.pulls.some((p) => p.thread?.running) ?? false;

  useEffect(() => {
    if (!anyRunning) return;

    const timer = window.setInterval(() => {
      void fetchQueue({ silent: true });
    }, 8000);
    return () => window.clearInterval(timer);
  }, [anyRunning, fetchQueue]);

  useEffect(() => {
    const onFocus = () => {
      if (Date.now() - lastFetchedRef.current < FOCUS_COOLDOWN_MS) return;

      void fetchQueue({ silent: true });
    };
    window.addEventListener("focus", onFocus);
    return () => window.removeEventListener("focus", onFocus);
  }, [fetchQueue]);

  const quickMerge = useCallback(
    async (pull: GitCenterPullItem) => {
      const key = `${pull.projectId}#${pull.number}`;
      setBusyKey(key);
      try {
        const res = await attempt("Could not merge pull request", () =>
          postJson<{ merged: boolean; queued: boolean; message: string }>(
            `/git-center/projects/${pull.projectId}/pulls/${pull.number}/merge`,
            { method: "squash" },
          ),
        );

        if (!res) return false;

        toast.add({ title: res.message, type: "success" });
        await fetchQueue({ silent: true });
        return true;
      } finally {
        setBusyKey(null);
      }
    },
    [fetchQueue],
  );

  const quickUpdateBranch = useCallback(
    async (pull: GitCenterPullItem) => {
      const key = `${pull.projectId}#${pull.number}`;
      setBusyKey(key);
      try {
        const res = await attempt("Could not update branch", () =>
          postJson<{ message: string }>(
            `/git-center/projects/${pull.projectId}/pulls/${pull.number}/update-branch`,
            {},
          ),
        );

        if (!res) return false;

        toast.add({ title: res.message, type: "success" });
        await fetchQueue({ silent: true });
        return true;
      } finally {
        setBusyKey(null);
      }
    },
    [fetchQueue],
  );

  const handoff = useCallback(
    async (projectId: string, input: GitCenterHandoffInput, busyId?: string) => {
      setBusyKey(busyId ?? `handoff:${projectId}`);
      try {
        const sanitized =
          input.kind === "fix_ci" && input.logSnippet && input.logSnippet.length > 12_000
            ? { ...input, logSnippet: input.logSnippet.slice(-12_000) }
            : input;
        const canSelectRuntime =
          sanitized.kind !== "resolve_conflicts" && sanitized.kind !== "ship_thread";
        const runtimeId = canSelectRuntime
          ? (sanitized.runtimeId ?? computer.runtimeId)
          : undefined;
        const body = runtimeId ? { ...sanitized, runtimeId } : sanitized;
        const result = await attempt("Could not hand off to agent", () =>
          postJson<GitCenterHandoffResult>(`/git-center/projects/${projectId}/handoff`, body),
        );

        if (!result) return null;

        toast.add({
          title: result.created ? "Started agent thread" : "Sent task to PR thread",
          type: "success",
        });
        await navigate({ to: "/threads/$threadId", params: { threadId: result.threadId } });
        return result;
      } finally {
        setBusyKey(null);
      }
    },
    [computer.runtimeId, navigate],
  );

  const refresh = useCallback(() => {
    void fetchQueue({ silent: true });
  }, [fetchQueue]);

  return {
    queue,
    loading,
    refreshing,
    error,
    busyKey,
    refresh,
    quickMerge,
    quickUpdateBranch,
    handoff,
  };
}
