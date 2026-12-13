import { atom, getDefaultStore } from "jotai";
import { atomWithStorage, createJSONStorage, RESET } from "jotai/utils";

import { safeStorage } from "@aven/ui/use-local-storage";
import { registerUserState } from "@/lib/user-state";

import type {
  GitCenterCommitFilters,
  GitCenterInspector,
  GitCenterOverview,
  GitCenterQueueResponse,
  GitCenterTarget,
  GitCenterView,
} from "../types";

export const gitQueueAtom = atom<GitCenterQueueResponse | null>(null);

export const gitOverviewsAtom = atom<Record<string, GitCenterOverview>>({});

export const gitViewByProjectAtom = atomWithStorage<Record<string, GitCenterView>>(
  "aven.git-center.views",
  {},
  createJSONStorage<Record<string, GitCenterView>>(() => safeStorage),
  { getOnInit: true },
);

registerUserState(() => getDefaultStore().set(gitViewByProjectAtom, RESET));

export const gitTargetByProjectAtom = atom<Record<string, GitCenterTarget>>({});

export const gitInspectorByProjectAtom = atom<Record<string, GitCenterInspector>>({});

export const gitCommitFiltersByProjectAtom = atom<Record<string, GitCenterCommitFilters>>({});
