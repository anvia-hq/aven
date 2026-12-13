import {
  BRANCH_PREFIX_MAX,
  DEFAULT_BRANCH_PREFIX,
  normalizeBranchPrefix,
  parseBranchPrefix,
} from "@aven/protocol/thread-branch";
import { toast } from "@aven/ui/toast";
import { useCallback, useEffect, useRef, useState } from "react";

import { api, attempt, postJson } from "@/lib/api";

type PreferencesResponse = { branchPrefix?: string | null };

export function useBranchPrefix() {
  const [saved, setSaved] = useState<string | null>(null);
  const [text, setText] = useState("");
  const [saving, setSaving] = useState(false);
  const dirtyRef = useRef(false);

  useEffect(() => {
    let current = true;
    api<PreferencesResponse>("/preferences")
      .then((preferences) => {
        if (!current) return;

        const prefix = preferences.branchPrefix ?? null;
        setSaved(prefix);

        if (!dirtyRef.current) setText(prefix ?? "");
      })
      .catch(() => undefined);
    return () => void (current = false);
  }, []);

  const editText = useCallback((value: string) => {
    dirtyRef.current = true;
    setText(value);
  }, []);

  const commit = useCallback(async () => {
    const normalized = normalizeBranchPrefix(text);

    if (normalized !== null && parseBranchPrefix(normalized) === null) {
      setText(saved ?? "");
      toast.add({
        title: "Invalid branch prefix",
        description: `Use letters, numbers, dots, underscores, hyphens, or slashes (up to ${BRANCH_PREFIX_MAX} characters).`,
        type: "error",
      });
      return;
    }

    if (normalized === saved) {
      setText(normalized ?? "");
      return;
    }

    setSaving(true);
    try {
      const result = await attempt("Could not save branch prefix", () =>
        postJson<{ branchPrefix: string | null }>(
          "/preferences/branch-prefix",
          { branchPrefix: normalized },
          "PUT",
        ),
      );

      if (!result) {
        setText(saved ?? "");
        return;
      }

      setSaved(result.branchPrefix);
      dirtyRef.current = false;
      setText(result.branchPrefix ?? "");
      toast.add({
        title: "Branch prefix saved",
        description: `New threads will branch as ${result.branchPrefix ?? DEFAULT_BRANCH_PREFIX}/<id>.`,
        type: "success",
      });
    } finally {
      setSaving(false);
    }
  }, [saved, text]);

  const normalizedText = normalizeBranchPrefix(text);
  const previewPrefix =
    (normalizedText !== null ? parseBranchPrefix(normalizedText) : null) ??
    saved ??
    DEFAULT_BRANCH_PREFIX;

  return { text, setText: editText, commit, saving, previewPrefix };
}
