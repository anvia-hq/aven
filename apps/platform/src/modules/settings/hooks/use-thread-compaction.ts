import { useAtom } from "jotai";
import { useCallback, useEffect, useRef, useState } from "react";

import {
  COMPACT_TOKENS,
  DEFAULT_CUSTOM_COMPACT_TOKENS,
  parseCompactionTokens,
} from "@aven/protocol/compaction";
import type { CompactionMode } from "@aven/protocol/types";
import { toast } from "@aven/ui/toast";
import { api, attempt, postJson } from "@/lib/api";

import { compactionAtom } from "../atoms/compaction-atom";
import type { CompactionSettings } from "../types";

type PreferencesResponse = { compaction?: CompactionSettings };

export function useThreadCompaction() {
  const [sharedCompaction, setSharedCompaction] = useAtom(compactionAtom);
  const initial = sharedCompaction ?? { mode: "auto" as const, afterTokens: null };
  const [saved, setSaved] = useState<CompactionSettings>(initial);
  const [mode, setMode] = useState<CompactionMode>(initial.mode);
  const [text, setText] = useState(initial.afterTokens?.toString() ?? "");
  const modeRef = useRef<CompactionMode>(initial.mode);
  const requestSeq = useRef(0);
  const queue = useRef<Promise<unknown>>(Promise.resolve());

  useEffect(() => {
    let current = true;
    api<PreferencesResponse>("/preferences")
      .then((preferences) => {
        if (!current || !preferences.compaction || requestSeq.current > 0) return;

        setSaved(preferences.compaction);
        setSharedCompaction(preferences.compaction);
        modeRef.current = preferences.compaction.mode;
        setMode(preferences.compaction.mode);
        setText(preferences.compaction.afterTokens?.toString() ?? "");
      })
      .catch(() => undefined);
    return () => void (current = false);
  }, [setSharedCompaction]);

  const persist = useCallback(
    (next: CompactionSettings) => {
      const seq = ++requestSeq.current;
      const request = queue.current.then(() =>
        attempt("Could not save compaction setting", () =>
          postJson<CompactionSettings>("/preferences/compaction", next, "PUT"),
        ),
      );

      queue.current = request;
      return request.then((done) => {
        if (seq !== requestSeq.current) return true;

        if (!done) return false;

        setSaved(done);
        setSharedCompaction(done);
        modeRef.current = done.mode;
        setMode(done.mode);
        setText(done.afterTokens?.toString() ?? "");
        let description = "Threads will compact automatically at 70% of the context window.";

        if (done.mode === "disabled") description = "Automatic compaction is disabled for threads.";
        else if (done.mode === "custom" && done.afterTokens !== null) {
          description = `Threads will compact after ${done.afterTokens.toLocaleString()} tokens.`;
        }

        toast.add({ title: "Compaction setting saved", description, type: "success" });
        return true;
      });
    },
    [setSharedCompaction],
  );

  const chooseMode = useCallback(
    async (nextMode: CompactionMode) => {
      if (nextMode === modeRef.current) return;

      modeRef.current = nextMode;
      setMode(nextMode);

      if (nextMode !== "custom") {
        const ok = await persist({ mode: nextMode, afterTokens: null });

        if (!ok) {
          modeRef.current = saved.mode;
          setMode(saved.mode);
          setText(saved.afterTokens?.toString() ?? "");
        }

        return;
      }

      const existing = saved.afterTokens ?? DEFAULT_CUSTOM_COMPACT_TOKENS;
      setText(existing.toString());
      const ok = await persist({ mode: "custom", afterTokens: existing });

      if (!ok) {
        modeRef.current = saved.mode;
        setMode(saved.mode);
        setText(saved.afterTokens?.toString() ?? "");
      }
    },
    [persist, saved],
  );

  const commitTokens = useCallback(async () => {
    if (modeRef.current !== "custom") return;

    const parsed = parseCompactionTokens(text);

    if (parsed === null) {
      setText((saved.afterTokens ?? DEFAULT_CUSTOM_COMPACT_TOKENS).toString());
      toast.add({
        title: "Invalid token limit",
        description: `Enter a whole number between ${COMPACT_TOKENS.min.toLocaleString()} and ${COMPACT_TOKENS.max.toLocaleString()}.`,
        type: "error",
      });
      return;
    }

    if (parsed === saved.afterTokens && saved.mode === "custom") return;

    const ok = await persist({ mode: "custom", afterTokens: parsed });

    if (!ok) setText((saved.afterTokens ?? DEFAULT_CUSTOM_COMPACT_TOKENS).toString());
  }, [persist, saved, text]);

  return { mode, text, setText, chooseMode, commitTokens };
}
