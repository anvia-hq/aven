import { atom, getDefaultStore } from "jotai";

import { registerUserState } from "@/lib/user-state";

import type { CompactionSettings } from "../types";

export const compactionAtom = atom<CompactionSettings | null>(null);

registerUserState(() => getDefaultStore().set(compactionAtom, null));
