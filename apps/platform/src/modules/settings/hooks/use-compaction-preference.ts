import { useAtom } from "jotai";
import { useEffect } from "react";

import { api } from "@/lib/api";

import { compactionAtom } from "../atoms/compaction-atom";
import type { CompactionSettings } from "../types";

type PreferencesResponse = { compaction?: CompactionSettings };

export function useCompactionPreference() {
  const [compaction, setCompaction] = useAtom(compactionAtom);

  useEffect(() => {
    if (compaction !== null) return;

    let current = true;
    api<PreferencesResponse>("/preferences")
      .then((preferences) => {
        if (!current) return;

        setCompaction(preferences.compaction ?? { mode: "auto", afterTokens: null });
      })
      .catch(() => undefined);
    return () => void (current = false);
  }, [compaction, setCompaction]);

  return { compaction };
}
