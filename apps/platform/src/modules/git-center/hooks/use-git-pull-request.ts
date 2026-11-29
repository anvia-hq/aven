import { useCallback, useEffect, useRef, useState } from "react";

import { toast } from "@aven/ui/toast";
import { api, attempt, errorMessage, postJson } from "@/lib/api";

import type { GitCenterCheckLogResponse, GitCenterPullDetailResponse } from "../types";

export function useGitPullRequest(
  projectId: string | null,
  pullNumber: number | null,
  onMutated: () => void,
) {
  const [data, setData] = useState<GitCenterPullDetailResponse | null>(null);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [logsByCheck, setLogsByCheck] = useState<Record<number, GitCenterCheckLogResponse>>({});
  const [loadingCheckId, setLoadingCheckId] = useState<number | null>(null);

  const loadSeq = useRef(0);
  const activeKeyRef = useRef<string | null>(null);
  const abortRef = useRef<AbortController | null>(null);
  const logAbortRef = useRef<AbortController | null>(null);

  const activeKey = projectId && pullNumber ? `${projectId}:${pullNumber}` : null;
  activeKeyRef.current = activeKey;

  const load = useCallback(async () => {
    abortRef.current?.abort();

    if (!projectId || !pullNumber) {
      setData(null);
      setLoading(false);
      return;
    }

    const seq = ++loadSeq.current;
    const controller = new AbortController();
    abortRef.current = controller;
    setLoading(true);
    try {
      const response = await api<GitCenterPullDetailResponse>(
        `/git-center/projects/${projectId}/pulls/${pullNumber}`,
        { signal: controller.signal },
      );

      if (loadSeq.current !== seq || controller.signal.aborted) return;

      setData(response);
    } catch (failure) {
      if (loadSeq.current !== seq || controller.signal.aborted) return;

      toast.add({
        title: "Could not load pull request",
        description: errorMessage(failure),
        type: "error",
      });
    } finally {
      if (loadSeq.current === seq) setLoading(false);
    }
  }, [projectId, pullNumber]);

  useEffect(() => {
    logAbortRef.current?.abort();
    logAbortRef.current = null;
    setLoadingCheckId(null);
    setLogsByCheck({});
    setData(null);
    void load();
    return () => {
      abortRef.current?.abort();
      logAbortRef.current?.abort();
    };
  }, [load]);

  const loadCheckLogs = useCallback(
    async (checkRunId: number) => {
      if (!projectId || !pullNumber) return null;

      logAbortRef.current?.abort();
      const controller = new AbortController();
      logAbortRef.current = controller;
      const keyAtStart = `${projectId}:${pullNumber}`;
      setLoadingCheckId(checkRunId);
      try {
        const result = await api<GitCenterCheckLogResponse>(
          `/git-center/projects/${projectId}/pulls/${pullNumber}/checks/${checkRunId}/logs`,
          { signal: controller.signal },
        );

        if (activeKeyRef.current !== keyAtStart || controller.signal.aborted) return null;

        setLogsByCheck((prev) => ({ ...prev, [checkRunId]: result }));
        return result;
      } catch (failure) {
        if (activeKeyRef.current !== keyAtStart || controller.signal.aborted) return null;

        toast.add({
          title: "Could not load CI logs",
          description: errorMessage(failure),
          type: "error",
        });
        return null;
      } finally {
        if (activeKeyRef.current === keyAtStart && logAbortRef.current === controller) {
          setLoadingCheckId((cur) => (cur === checkRunId ? null : cur));
        }
      }
    },
    [projectId, pullNumber],
  );

  const review = useCallback(
    async (event: "APPROVE" | "REQUEST_CHANGES" | "COMMENT", body: string) => {
      if (!projectId || !pullNumber) return false;

      setBusy(true);
      try {
        const res = await attempt("Could not submit review", () =>
          postJson<{ ok: true }>(`/git-center/projects/${projectId}/pulls/${pullNumber}/review`, {
            event,
            body,
          }),
        );

        if (!res) return false;

        toast.add({ title: "Review submitted", type: "success" });
        await load();
        onMutated();
        return true;
      } finally {
        setBusy(false);
      }
    },
    [load, onMutated, projectId, pullNumber],
  );

  const merge = useCallback(
    async (method: "merge" | "squash" | "rebase" | "enqueue") => {
      if (!projectId || !pullNumber) return false;

      setBusy(true);
      try {
        const res = await attempt("Could not merge pull request", () =>
          postJson<{ merged: boolean; queued: boolean; message: string }>(
            `/git-center/projects/${projectId}/pulls/${pullNumber}/merge`,
            { method },
          ),
        );

        if (!res) return false;

        toast.add({ title: res.message, type: "success" });
        await load();
        onMutated();
        return true;
      } finally {
        setBusy(false);
      }
    },
    [load, onMutated, projectId, pullNumber],
  );

  const updateBranch = useCallback(async () => {
    if (!projectId || !pullNumber) return false;

    setBusy(true);
    try {
      const res = await attempt("Could not update branch", () =>
        postJson<{ message: string }>(
          `/git-center/projects/${projectId}/pulls/${pullNumber}/update-branch`,
          {},
        ),
      );

      if (!res) return false;

      toast.add({ title: res.message, type: "success" });
      await load();
      onMutated();
      return true;
    } finally {
      setBusy(false);
    }
  }, [load, onMutated, projectId, pullNumber]);

  const setState = useCallback(
    async (state: "open" | "closed") => {
      if (!projectId || !pullNumber) return false;

      setBusy(true);
      try {
        const res = await attempt(`Could not ${state === "closed" ? "close" : "reopen"} PR`, () =>
          postJson(`/git-center/projects/${projectId}/pulls/${pullNumber}`, { state }, "PATCH"),
        );

        if (!res) return false;

        toast.add({
          title: state === "closed" ? `Closed PR #${pullNumber}` : `Reopened PR #${pullNumber}`,
          type: "success",
        });
        await load();
        onMutated();
        return true;
      } finally {
        setBusy(false);
      }
    },
    [load, onMutated, projectId, pullNumber],
  );

  const createPull = useCallback(
    async (input: {
      title: string;
      body?: string;
      head: string;
      base: string;
      draft?: boolean;
    }) => {
      if (!projectId) return null;

      setBusy(true);
      try {
        const res = await attempt("Could not create pull request", () =>
          postJson<{ number: number; title: string }>(
            `/git-center/projects/${projectId}/pulls`,
            input,
          ),
        );

        if (!res) return null;

        toast.add({ title: `Opened PR #${res.number}`, description: res.title, type: "success" });
        onMutated();
        return res;
      } finally {
        setBusy(false);
      }
    },
    [onMutated, projectId],
  );

  return {
    data,
    loading,
    busy,
    logsByCheck,
    loadingCheckId,
    reload: load,
    loadCheckLogs,
    review,
    merge,
    updateBranch,
    setState,
    createPull,
  };
}
