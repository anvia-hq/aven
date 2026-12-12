import { describe, expect, test } from "bun:test";

import { mergeModelFacts } from "./model-facts";

const catalog = {
  effortLevels: ["low", "high", "max"],
  defaultEffort: null,
  contextWindow: 1048576,
  label: "DeepSeek V4.1 Flash",
  supportsImages: false,
};

describe("the facts of an openai-compatible model", () => {
  test("are the vendor's own when the address says nothing it can use", () => {
    expect(mergeModelFacts(null, null, catalog, null)).toEqual(catalog);
  });

  test("are the gateway's for what it lists, and the vendor's for what it does not", () => {
    const gateway = {
      effortLevels: ["minimal", "max"],
      effortKnown: true,
      defaultEffort: "max",
      contextWindow: null,
      label: null,
      supportsImages: null,
    };

    expect(mergeModelFacts(null, gateway, catalog, null)).toEqual({
      effortLevels: ["minimal", "max"],
      defaultEffort: "max",
      contextWindow: 1048576,
      label: "DeepSeek V4.1 Flash",
      supportsImages: false,
    });
  });

  test("take no levels from the vendor when the gateway says the model takes none", () => {
    const gateway = {
      effortLevels: null,
      effortKnown: true,
      defaultEffort: null,
      contextWindow: 8000,
      label: null,
      supportsImages: null,
    };

    expect(mergeModelFacts(null, gateway, { ...catalog, defaultEffort: "high" }, null)).toEqual({
      effortLevels: null,
      defaultEffort: null,
      contextWindow: 8000,
      label: "DeepSeek V4.1 Flash",
      supportsImages: false,
    });
  });

  test("take the vendor's levels when the address only names the model", () => {
    const gateway = {
      effortLevels: null,
      effortKnown: false,
      defaultEffort: null,
      contextWindow: null,
      label: "DeepSeek-V4.1-Flash",
      supportsImages: null,
    };

    expect(mergeModelFacts(null, gateway, catalog, null)).toEqual({
      effortLevels: ["low", "high", "max"],
      defaultEffort: null,
      contextWindow: 1048576,
      label: "DeepSeek-V4.1-Flash",
      supportsImages: false,
    });
  });

  test("fall back to model-name lookup and let custom specs override every field", () => {
    const byName = {
      effortLevels: ["low", "high"],
      defaultEffort: "low",
      contextWindow: 128000,
      label: "Fallback Name",
      supportsImages: true,
    };

    expect(mergeModelFacts(null, null, null, byName)).toEqual(byName);

    expect(
      mergeModelFacts(
        {
          id: "m",
          contextWindow: 64000,
          effortLevels: null,
          supportsImages: false,
          label: "Custom Model",
        },
        {
          effortLevels: ["high"],
          effortKnown: true,
          defaultEffort: "high",
          contextWindow: 32000,
          label: "Gateway Model",
          supportsImages: true,
        },
        catalog,
        byName,
      ),
    ).toEqual({
      effortLevels: null,
      defaultEffort: null,
      contextWindow: 64000,
      label: "Custom Model",
      supportsImages: false,
    });
  });

  test("are nothing at all when neither source knows the model", () => {
    expect(mergeModelFacts(null, null, null, null)).toEqual({
      effortLevels: null,
      defaultEffort: null,
      contextWindow: null,
      label: null,
      supportsImages: null,
    });
  });

  test("merges maxOutputTokens from custom overrides before vendor facts", () => {
    expect(
      mergeModelFacts(
        { id: "m", maxOutputTokens: 64_000 },
        null,
        { ...catalog, maxOutputTokens: 32_000 },
        null,
      ),
    ).toEqual({
      ...catalog,
      maxOutputTokens: 64_000,
    });
    expect(mergeModelFacts(null, null, { ...catalog, maxOutputTokens: 32_000 }, null)).toEqual({
      ...catalog,
      maxOutputTokens: 32_000,
    });
  });
});
