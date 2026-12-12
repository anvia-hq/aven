import { useSetAtom } from "jotai";
import { useCallback } from "react";

import { explorerAtom } from "../atoms/explorer-atom";
import { withFileOpen } from "../explorer";

export function useOpenInExplorer(threadId: string) {
  const setState = useSetAtom(explorerAtom(threadId));
  return useCallback((path: string) => setState((state) => withFileOpen(state, path)), [setState]);
}
