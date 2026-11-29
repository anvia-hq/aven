import { afterEach, describe, expect, test } from "bun:test";

import {
  cloudEnabled,
  cloudProviderNames,
  disabledTemplateIds,
  enabledCloudProviders,
  enabledTemplateIds,
} from "./cloud-config";
import { setSandboxSettings } from "./settings";

afterEach(() => setSandboxSettings(null));

describe("the sandbox platform", () => {
  test("nothing is offered until the platform saves a sandbox", () => {
    expect(enabledCloudProviders()).toEqual([]);
    expect(cloudEnabled("boat")).toBe(false);
    expect(cloudEnabled("lizard")).toBe(false);
    expect(cloudEnabled("sprites")).toBe(false);
    expect(cloudEnabled("fleet")).toBe(false);
  });

  test("boat is offered with its key alone, and lizard, sprites, or fleet are not", () => {
    setSandboxSettings({ provider: "boat", base: "", apiKey: "boat_test_key", runnerUrl: "" });

    expect(enabledCloudProviders()).toEqual(["boat"]);
    expect(cloudEnabled("boat")).toBe(true);
    expect(cloudEnabled("lizard")).toBe(false);
    expect(cloudEnabled("sprites")).toBe(false);
    expect(cloudEnabled("fleet")).toBe(false);
    expect(cloudEnabled("vercel")).toBe(false);
  });

  test("fleet needs both server address and api token", () => {
    setSandboxSettings({ provider: "fleet", base: "", apiKey: "fleet_tok", runnerUrl: "" });
    expect(enabledCloudProviders()).toEqual([]);

    setSandboxSettings({
      provider: "fleet",
      base: "https://fleet.example.com",
      apiKey: "fleet_tok",
      runnerUrl: "",
    });
    expect(enabledCloudProviders()).toEqual(["fleet"]);
    expect(cloudEnabled("fleet")).toBe(true);
  });

  test("lizard is offered with its key alone", () => {
    setSandboxSettings({
      provider: "lizard",
      base: "",
      project: "my-project",
      apiKey: "liz_test_key",
      runnerUrl: "",
    });

    expect(enabledCloudProviders()).toEqual(["lizard"]);
    expect(cloudEnabled("lizard")).toBe(true);
    expect(cloudEnabled("boat")).toBe(false);
  });

  test("only the saved platform has a template on offer", () => {
    setSandboxSettings({ provider: "boat", base: "", apiKey: "boat_test_key", runnerUrl: "" });

    expect(enabledTemplateIds()).toHaveLength(1);
    expect(disabledTemplateIds()).toHaveLength(3);
  });

  test("the registry names one cloud provider per folder", () => {
    expect(cloudProviderNames()).toEqual(["boat", "lizard", "sprites", "fleet"]);
  });
});
