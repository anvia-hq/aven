import { getDefaultStore } from "jotai";
import { atomWithStorage, RESET } from "jotai/utils";

import { registerUserState } from "@/lib/user-state";

import type { UpdateAsked } from "../types";

export const updatingAtom = atomWithStorage<Record<string, UpdateAsked>>(
  "aven.runtimes.updating",
  {},
);

registerUserState(() => getDefaultStore().set(updatingAtom, RESET));
