import type { ExplorerState } from "./types";

export const INITIAL_EXPLORER: ExplorerState = {
  expanded: [],
  open: [],
  active: null,
  treeShown: true,
};

export function withFileOpen(state: ExplorerState, path: string): ExplorerState {
  const known = { ...INITIAL_EXPLORER, ...state };
  return {
    ...known,
    open: known.open.includes(path) ? known.open : [...known.open, path],
    active: path,
  };
}
