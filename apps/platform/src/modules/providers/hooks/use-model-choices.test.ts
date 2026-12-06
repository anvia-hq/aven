import { describe, expect, test } from "bun:test";

import type { Provider } from "../types";
import { buildModelChoices, modelLabelOf } from "./use-model-choices";

function compatibleProvider(overrides: Partial<Provider> = {}): Provider {
  return {
    id: "p1",
    kind: "openai-compatible",
    name: "Devscale Gateway",
    baseUrl: "https://gateway.devscale.id/v1",
    modelId: "deepseek-v4.1-flash",
    wireProtocol: "openai-chat",
    catalogVendor: null,
    customModels: [
      { id: "deepseek-v4.1-flash", label: "DeepSeek V4.1 Flash" },
      { id: "glm-5.3", label: "GLM 5.3" },
    ],
    keyHint: "01QQ",
    isDefault: true,
    createdAt: "2026-01-01T00:00:00.000Z",
    updatedAt: "2026-01-01T00:00:00.000Z",
    hasKey: true,
    backend: "native",
    ...overrides,
  };
}

describe("buildModelChoices", () => {
  test("includes customModels and their labels before server models load", () => {
    const provider = compatibleProvider();
    const choices = buildModelChoices([provider], {});

    expect(choices.map((c) => ({ id: c.modelId, label: c.label }))).toEqual([
      { id: "deepseek-v4.1-flash", label: "DeepSeek V4.1 Flash" },
      { id: "glm-5.3", label: "GLM 5.3" },
    ]);
    expect(modelLabelOf([provider], {}, provider.id, "glm-5.3")).toBe("GLM 5.3");
  });

  test("merges server-listed models without duplicates and prefers server labels", () => {
    const provider = compatibleProvider();
    const byProvider = {
      [provider.id]: {
        models: ["glm-5.3", "gpt-6-luna"],
        labels: { "glm-5.3": "GLM 5.3 Server", "gpt-6-luna": "GPT-6 Luna" },
      },
    };
    const choices = buildModelChoices([provider], byProvider);

    expect(choices.map((c) => ({ id: c.modelId, label: c.label }))).toEqual([
      { id: "deepseek-v4.1-flash", label: "DeepSeek V4.1 Flash" },
      { id: "glm-5.3", label: "GLM 5.3 Server" },
      { id: "gpt-6-luna", label: "GPT-6 Luna" },
    ]);
    expect(modelLabelOf([provider], byProvider, provider.id, "glm-5.3")).toBe("GLM 5.3 Server");
  });
});
