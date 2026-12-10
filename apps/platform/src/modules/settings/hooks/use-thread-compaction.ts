import { useCallback, useEffect, useState } from "react";

import { COMPACT_TOKENS } from "@aven/protocol/compaction";
import type { CompactionMode } from "@aven/protocol/types";
import { toast } from "@aven/ui/toast";
import { api, attempt, postJson } from "@/lib/api";

import type { CompactionSettings } from "../types";

type PreferencesResponse = { compaction?: CompactionSettings };

const DEFAULT_CUSTOM_TOKENS = 50_000;

export function parseCompactionTokens(text: string): number | null {
  const trimmed = text.trim();

  if (!trimmed) return null;

  const value = Number(trimmed);
  const { min, max } = COMPACT_TOKENS;

  if (!Number.isInteger(value) || value < min || value > max) return null;

  return value;
}

export function useThreadCompaction() {
  const [saved, setSaved] = useState<CompactionSettings>({ mode: "auto", afterTokens: null });
  const [mode, setMode] = useState<CompactionMode>("auto");
  const [text, setText] = useState("");

  useEffect(() => {
    let current = true;
    api<PreferencesResponse>("/preferences")
      .then((preferences) => {
        if (!current || !preferences.compaction) return;

        setSaved(preferences.compaction);
        setMode(preferences.compaction.mode);
        setText(preferences.compaction.afterTokens?.toString() ?? "");
      })
      .catch(() => undefined);
    return () => void (current = false);
  }, []);

  const persist = useCallback(async (next: CompactionSettings) => {
    const done = await attempt("Could not save compaction setting", () =>
      postJson<CompactionSettings>("/preferences/compaction", next, "PUT"),
    );

    if (!done) return false;

    setSaved(done);
    setMode(done.mode);
    setText(done.afterTokens?.toString() ?? "");
    let description = "Threads will compact automatically at 70% of the context window.";

    if (done.mode === "disabled") description = "Automatic compaction is disabled for threads.";
    else if (done.mode === "custom" && done.afterTokens !== null) {
      description = `Threads will compact after ${done.afterTokens.toLocaleString()} tokens.`;
    }

    toast.add({ title: "Compaction setting saved", description, type: "success" });
    return true;
  }, []);

  const chooseMode = useCallback(
    async (nextMode: CompactionMode) => {
      if (nextMode === mode) return;

      setMode(nextMode);

      if (nextMode !== "custom") {
        const ok = await persist({ mode: nextMode, afterTokens: null });

        if (!ok) {
          setMode(saved.mode);
          setText(saved.afterTokens?.toString() ?? "");
        }

        return;
      }

      const existing = saved.afterTokens ?? DEFAULT_CUSTOM_TOKENS;
      setText(existing.toString());
      const ok = await persist({ mode: "custom", afterTokens: existing });

      if (!ok) {
        setMode(saved.mode);
        setText(saved.afterTokens?.toString() ?? "");
      }
    },
    [mode, persist, saved],
  );

  const commitTokens = useCallback(async () => {
    if (mode !== "custom") return;

    const parsed = parseCompactionTokens(text);

    if (parsed === null) {
      setText((saved.afterTokens ?? DEFAULT_CUSTOM_TOKENS).toString());
      toast.add({
        title: "Invalid token limit",
        description: `Enter a whole number between ${COMPACT_TOKENS.min.toLocaleString()} and ${COMPACT_TOKENS.max.toLocaleString()}.`,
        type: "error",
      });
      return;
    }

    if (parsed === saved.afterTokens && saved.mode === "custom") return;

    const ok = await persist({ mode: "custom", afterTokens: parsed });

    if (!ok) setText((saved.afterTokens ?? DEFAULT_CUSTOM_TOKENS).toString());
  }, [mode, persist, saved, text]);

  return { mode, text, setText, chooseMode, commitTokens };
}
