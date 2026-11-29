import { setSandboxSettings } from "@aven/sandbox/settings";
import type { SandboxProviderName } from "@aven/sandbox/settings";

import { runtimesService } from "../modules/runtimes/service";

const SETTINGS = {
  boat: { provider: "boat", base: "", project: "", apiKey: "boat_test_key", runnerUrl: "" },
  lizard: {
    provider: "lizard",
    base: "",
    project: "proj_test",
    apiKey: "liz_test_key",
    runnerUrl: "",
  },
  sprites: {
    provider: "sprites",
    base: "",
    project: "",
    apiKey: "sprites_test_token",
    runnerUrl: "",
  },
  fleet: {
    provider: "fleet",
    base: "https://fleet.test",
    project: "",
    apiKey: "fleet_test_token",
    runnerUrl: "",
  },
} as const;

export async function useSandboxPlatform(provider: SandboxProviderName, apiKey?: string) {
  setSandboxSettings({ ...SETTINGS[provider], apiKey: apiKey ?? SETTINGS[provider].apiKey });
  await runtimesService.ensureCloud();
}

export const clearSandboxPlatform = () => setSandboxSettings(null);
