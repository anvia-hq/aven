import { atomWithStorage, createJSONStorage } from "jotai/utils";

import { forgetStoredKeysStartingWith, registerUserState } from "@/lib/user-state";

import { INITIAL_EXPLORER } from "../explorer";
import type { ExplorerState } from "../types";

const PREFIX = "aven.files.";

function makeExplorerAtom(threadId: string) {
  return atomWithStorage(
    `${PREFIX}${threadId}`,
    INITIAL_EXPLORER,
    createJSONStorage<ExplorerState>(),
    { getOnInit: true },
  );
}

const explorerAtoms = new Map<string, ReturnType<typeof makeExplorerAtom>>();

export function explorerAtom(threadId: string) {
  const known = explorerAtoms.get(threadId);

  if (known) return known;

  const made = makeExplorerAtom(threadId);
  explorerAtoms.set(threadId, made);
  return made;
}

registerUserState(() => {
  explorerAtoms.clear();
  forgetStoredKeysStartingWith(PREFIX);
});
