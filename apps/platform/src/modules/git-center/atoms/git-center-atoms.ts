import { atom } from "jotai";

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

export const gitViewByProjectAtom = atom<Record<string, GitCenterView>>({});

export const gitTargetByProjectAtom = atom<Record<string, GitCenterTarget>>({});

export const gitInspectorByProjectAtom = atom<Record<string, GitCenterInspector>>({});

export const gitCommitFiltersByProjectAtom = atom<Record<string, GitCenterCommitFilters>>({});
