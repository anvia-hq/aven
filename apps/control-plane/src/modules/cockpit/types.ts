import type { CockpitAccess } from "@aven/protocol/types";

export type CockpitCaller = {
  organizationId: string;
  access: CockpitAccess;
  onPersonsWord: boolean;
};
