import { useAtom } from "jotai";

import { explorerAtom } from "../atoms/explorer-atom";
import { INITIAL_EXPLORER, withFileOpen } from "../explorer";
import type { ExplorerState } from "../types";

export function useExplorerState(threadId: string) {
  const [state, setState] = useAtom(explorerAtom(threadId));
  const safe: ExplorerState = { ...INITIAL_EXPLORER, ...state };

  return {
    ...safe,
    toggleFolder: (path: string) =>
      setState({
        ...safe,
        expanded: safe.expanded.includes(path)
          ? safe.expanded.filter((open) => open !== path)
          : [...safe.expanded, path],
      }),
    openFile: (path: string) => setState(withFileOpen(safe, path)),
    select: (path: string) => setState({ ...safe, active: path }),
    closeFile: (path: string) => {
      const open = safe.open.filter((file) => file !== path);
      const at = safe.open.indexOf(path);
      const active =
        safe.active === path ? (open[Math.min(at, open.length - 1)] ?? null) : safe.active;
      setState({ ...safe, open, active });
    },
    toggleTree: () => setState({ ...safe, treeShown: !safe.treeShown }),
  };
}
