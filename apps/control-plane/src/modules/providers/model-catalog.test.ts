import { describe, expect, test } from "bun:test";

import { createModelCatalog, looksLikeChatModel } from "./model-catalog";

const catalog = {
  openai: {
    models: {
      "gpt-5.6": {
        tool_call: true,
        modalities: { input: ["text", "image"], output: ["text"] },
        limit: { context: 400000 },
      },
      "o4-mini": { tool_call: true, modalities: { output: ["text"] }, status: "deprecated" },
      "gpt-image-2": { tool_call: false, modalities: { output: ["image"] } },
    },
  },
  anthropic: {
    models: {
      "claude-sonnet-5": { tool_call: true, modalities: { output: ["text"] } },
      "claude-text-only": { tool_call: true, modalities: { input: ["text"], output: ["text"] } },
      "claude-haiku-5-5": {
        tool_call: true,
        modalities: { output: ["text"] },
        reasoning_options: [{ type: "toggle" }, { type: "effort", values: ["low", "high"] }],
      },
      "claude-haiku-4-5": {
        tool_call: true,
        modalities: { output: ["text"] },
        reasoning_options: [{ type: "budget_tokens", min: 1024 }],
      },
    },
  },
  deepseek: {
    models: {
      "deepseek-flash": {
        name: "DeepSeek V4.1 Flash",
        tool_call: true,
        modalities: { input: ["text", "image"], output: ["text"] },
        reasoning_options: [{ type: "toggle" }, { type: "effort", values: ["low", "high", "max"] }],
        limit: { context: 1048576 },
      },
      "deepseek-quiet": { tool_call: true, modalities: { output: ["text"] } },
    },
  },
};

const url = () => "https://catalog.test/api.json";

const serving = (body: unknown, calls = { n: 0 }) =>
  Object.assign(
    (async () => {
      calls.n++;
      return Response.json(body);
    }) as unknown as typeof fetch,
    { calls },
  );

describe("a catalog with entries that are not models", () => {
  test("skips them and still serves the rest", async () => {
    const models = { ...catalog.openai.models, "gpt-null": null, "gpt-text": "x" };
    const served = createModelCatalog(serving({ openai: { models } }), Date.now, url);
    expect(await served.chatModels("openai", ["o4-mini", "gpt-5.6"])).toEqual(["gpt-5.6"]);
  });
});

describe("modelCatalog", () => {
  test("keeps models that call tools and answer in text, and drops the rest", async () => {
    const models = createModelCatalog(serving(catalog), Date.now, url);
    const ids = ["gpt-5.6", "o4-mini", "gpt-image-2", "text-embedding-3-small", "whisper-1"];
    expect(await models.chatModels("openai", ids)).toEqual(["gpt-5.6"]);
  });

  test("an id the catalog lacks falls back to the name check", async () => {
    const models = createModelCatalog(serving(catalog), Date.now, url);
    expect(await models.chatModels("openai", ["gpt-5.7-preview", "tts-2"])).toEqual([
      "gpt-5.7-preview",
    ]);
    expect(await models.chatModels("anthropic", ["claude-new-9", "other"])).toEqual([
      "claude-new-9",
    ]);
  });

  test("when models.dev is down it falls back to the name check, then retries later", async () => {
    let time = 0;
    let up = false;
    const calls = { n: 0 };
    const fetchFn = (async () => {
      calls.n++;

      if (!up) throw new Error("down");

      return Response.json(catalog);
    }) as unknown as typeof fetch;
    const models = createModelCatalog(fetchFn, () => time, url);

    expect(await models.chatModels("openai", ["gpt-5.6", "whisper-1", "o4-mini"])).toEqual([
      "gpt-5.6",
      "o4-mini",
    ]);
    await models.chatModels("openai", []);
    expect(calls.n).toBe(1);

    up = true;
    time += 6 * 60 * 1000;
    expect(await models.chatModels("openai", ["o4-mini"])).toEqual([]);
    expect(calls.n).toBe(2);
  });

  test("callers racing on a cold cache share one load and all get its data", async () => {
    let release = () => {};
    const gate = new Promise<void>((resolve) => {
      release = resolve;
    });
    const calls = { n: 0 };
    const fetchFn = (async () => {
      calls.n++;
      await gate;
      return Response.json(catalog);
    }) as unknown as typeof fetch;
    const models = createModelCatalog(fetchFn, () => 0, url);

    const first = models.chatModels("openai", ["gpt-5.6", "whisper-1"]);
    const second = models.canRun("openai", "gpt-image-2");
    const third = models.efforts("anthropic", "claude-haiku-5-5");
    release();

    expect(await first).toEqual(["gpt-5.6"]);
    expect(await second).toBe(false);
    expect(await third).toEqual(["low", "high"]);
    expect(calls.n).toBe(1);
  });

  test("a failed first load is the same for callers racing it, and a later call recovers", async () => {
    let time = 0;
    let up = false;
    const calls = { n: 0 };
    const fetchFn = (async () => {
      calls.n++;

      if (!up) throw new Error("down");

      return Response.json(catalog);
    }) as unknown as typeof fetch;
    const models = createModelCatalog(fetchFn, () => time, url);

    const [deprecated, unusable] = await Promise.all([
      models.chatModels("openai", ["o4-mini"]),
      models.chatModels("openai", ["gpt-image-2"]),
    ]);
    expect(deprecated).toEqual(["o4-mini"]);
    expect(unusable).toEqual([]);
    expect(calls.n).toBe(1);

    await models.chatModels("openai", []);
    expect(calls.n).toBe(1);

    up = true;
    time += 5 * 60 * 1000;
    expect(await models.chatModels("openai", ["o4-mini"])).toEqual([]);
    expect(calls.n).toBe(2);
  });

  test("a catalog address that throws is a failed refresh, not a failed call", async () => {
    let time = 0;
    let broken = true;
    const calls = { n: 0 };
    const models = createModelCatalog(
      serving(catalog, calls),
      () => time,
      () => {
        if (broken) throw new Error("no catalog address");

        return "https://catalog.test/api.json";
      },
    );

    expect(await models.chatModels("openai", ["o4-mini"])).toEqual(["o4-mini"]);
    expect(calls.n).toBe(0);

    broken = false;
    time += 5 * 60 * 1000;
    expect(await models.chatModels("openai", ["o4-mini"])).toEqual([]);
    expect(calls.n).toBe(1);
  });

  test("a stale catalog keeps serving when a refresh fails", async () => {
    let time = 0;
    let up = true;
    const fetchFn = (async () => {
      if (!up) throw new Error("down");

      return Response.json(catalog);
    }) as unknown as typeof fetch;
    const models = createModelCatalog(fetchFn, () => time, url);
    expect(await models.canRun("openai", "gpt-image-2")).toBe(false);

    up = false;
    time += 25 * 60 * 60 * 1000;
    expect(await models.canRun("openai", "gpt-image-2")).toBe(false);
  });

  test("canRun refuses only what the catalog says cannot run; compatible servers are never gated", async () => {
    const models = createModelCatalog(serving(catalog), Date.now, url);
    expect(await models.canRun("openai", "gpt-5.6")).toBe(true);
    expect(await models.canRun("openai", "o4-mini")).toBe(true);
    expect(await models.canRun("openai", "gpt-image-2")).toBe(false);
    expect(await models.canRun("openai-compatible", "anything")).toBe(true);
    expect(looksLikeChatModel("openai-compatible", "x")).toBe(true);
  });

  test("seesImages refuses only a model the catalog says takes no images", async () => {
    const models = createModelCatalog(serving(catalog), Date.now, url);
    expect(await models.seesImages("openai", "gpt-5.6")).toBe(true);
    expect(await models.seesImages("anthropic", "claude-text-only")).toBe(false);
    expect(await models.seesImages("anthropic", "claude-sonnet-5")).toBe(true);
    expect(await models.seesImages("openai", "gpt-unknown")).toBe(true);
    expect(await models.seesImages("openai-compatible", "anything")).toBe(true);
  });

  test("efforts are the levels the catalog lists, and none for other kinds of reasoning", async () => {
    const models = createModelCatalog(serving(catalog), Date.now, url);
    expect(await models.efforts("anthropic", "claude-haiku-5-5")).toEqual(["low", "high"]);
    expect(await models.efforts("anthropic", "claude-haiku-4-5")).toBeNull();
    expect(await models.efforts("anthropic", "unknown")).toBeNull();
    expect(await models.efforts("openai-compatible", "x")).toBeNull();
  });
});

describe("contextWindow", () => {
  test("is the catalog's context limit, or null when it has none or the model is unknown", async () => {
    const models = createModelCatalog(serving(catalog), () => 0, url);
    expect(await models.contextWindow("openai", "gpt-5.6")).toBe(400000);
    expect(await models.contextWindow("openai", "o4-mini")).toBeNull();
    expect(await models.contextWindow("openai", "not-listed")).toBeNull();
    expect(await models.contextWindow("openai-compatible", "llama")).toBeNull();
  });

  test("the window index stays bounded, keeping the names most hosts share", async () => {
    const bulk: Record<string, unknown> = {};
    for (let i = 0; i < 20_000; i++) bulk[`vendor-${i}`] = { limit: { context: 1000 + i } };
    const shared = { models: { shared: { limit: { context: 4096 } } } };
    const models = createModelCatalog(
      serving({ hostA: { models: bulk }, hostB: shared, hostC: shared }),
      () => 0,
      url,
    );

    expect(await models.contextWindow("azure", "shared")).toBe(4096);
    let remembered = 0;
    for (let i = 0; i < 20_000; i++) {
      if ((await models.contextWindow("azure", `vendor-${i}`)) !== null) remembered++;
    }
    expect(remembered).toBeGreaterThan(0);
    expect(remembered).toBeLessThan(20_000);
  });

  test("an Azure deployment the azure entry lacks gets the window other hosts give the model", async () => {
    const models = createModelCatalog(
      serving({
        ...catalog,
        azure: { models: { "gpt-5.6": { limit: { context: 1050000 } } } },
        hostA: { models: { "DeepSeek-V4.1-Flash": { limit: { context: 1048576 } } } },
        hostB: { models: { "deepseek/deepseek-v4.1-flash": { limit: { context: 1048576 } } } },
        hostC: { models: { "deepseek-v4.1-flash": { limit: { context: 131072 } } } },
      }),
      () => 0,
      url,
    );
    expect(await models.contextWindow("azure", "gpt-5.6")).toBe(1050000);
    expect(await models.contextWindow("azure", "DeepSeek-V4.1-Flash")).toBe(1048576);
    expect(await models.contextWindow("azure", "never-heard-of")).toBeNull();
    expect(await models.contextWindow("openai", "deepseek-v4.1-flash")).toBeNull();
  });
});

describe("gemini in the catalog", () => {
  const google = {
    ...catalog,
    google: {
      models: {
        "gemini-2.5-pro": {
          tool_call: true,
          modalities: { input: ["text", "image"], output: ["text"] },
          limit: { context: 1048576 },
        },
        "gemini-live-x": { tool_call: false, modalities: { output: ["audio"] } },
      },
    },
  };

  test("is read from models.dev's google entry", async () => {
    const models = createModelCatalog(serving(google), () => 0, url);
    expect(await models.chatModels("gemini", ["gemini-2.5-pro", "gemini-live-x"])).toEqual([
      "gemini-2.5-pro",
    ]);
    expect(await models.contextWindow("gemini", "gemini-2.5-pro")).toBe(1048576);
    expect(await models.canRun("gemini", "gemini-live-x")).toBe(false);
  });

  test("falls back to a name check for models it does not list", () => {
    expect(looksLikeChatModel("gemini", "gemini-3.5-flash")).toBe(true);
    for (const id of [
      "gemini-embedding-001",
      "gemini-2.5-flash-preview-tts",
      "gemini-3-pro-image",
    ]) {
      expect(looksLikeChatModel("gemini", id)).toBe(false);
    }
    expect(looksLikeChatModel("gemini", "text-bison")).toBe(false);
  });
});

describe("bedrock in the catalog", () => {
  test("keeps chat models by name, takes windows from models.dev and offers no efforts", async () => {
    const models = createModelCatalog(
      serving({
        ...catalog,
        "amazon-bedrock": {
          models: {
            "openai.gpt-oss-120b-1:0": {
              tool_call: true,
              modalities: { output: ["text"] },
              limit: { context: 128000 },
              reasoning_options: [{ type: "effort", values: ["low", "high"] }],
            },
          },
        },
      }),
      () => 0,
      url,
    );
    expect(await models.contextWindow("bedrock", "openai.gpt-oss-120b-1:0")).toBe(128000);
    expect(await models.efforts("bedrock", "openai.gpt-oss-120b-1:0")).toBeNull();
    expect(
      await models.chatModels("bedrock", ["openai.gpt-oss-120b-1:0", "amazon.titan-embed-text-v2"]),
    ).toEqual(["openai.gpt-oss-120b-1:0"]);
    expect(looksLikeChatModel("bedrock", "us.anthropic.claude-sonnet-4-6")).toBe(true);
    expect(looksLikeChatModel("bedrock", "stability.stable-image-core")).toBe(false);
  });
});

describe("vertex in the catalog", () => {
  test("finds a model by its name without the publisher", async () => {
    const models = createModelCatalog(
      serving({
        ...catalog,
        "google-vertex": {
          models: {
            "gemini-2.5-flash": {
              tool_call: true,
              modalities: { input: ["text", "image"], output: ["text"] },
              limit: { context: 1048576 },
            },
            "gemini-live": { tool_call: false, modalities: { output: ["audio"] } },
          },
        },
      }),
      () => 0,
      url,
    );
    expect(await models.contextWindow("vertex", "google/gemini-2.5-flash")).toBe(1048576);
    expect(await models.canRun("vertex", "google/gemini-live")).toBe(false);
    expect(await models.canRun("vertex", "meta/llama-4")).toBe(true);
    expect(await models.efforts("vertex", "google/gemini-2.5-flash")).toBeNull();
  });
});

describe("a preset vendor's models", () => {
  test("are read under the vendor's own key, with the levels and window it lists", async () => {
    const models = createModelCatalog(serving(catalog), () => 0, url);

    expect(await models.vendorModel("deepseek", "deepseek-flash")).toEqual({
      effortLevels: ["low", "high", "max"],
      defaultEffort: null,
      contextWindow: 1048576,
      label: "DeepSeek V4.1 Flash",
      supportsImages: true,
    });
    expect(await models.vendorModel("deepseek", "deepseek-flash:free")).toEqual({
      effortLevels: ["low", "high", "max"],
      defaultEffort: null,
      contextWindow: 1048576,
      label: "DeepSeek V4.1 Flash",
      supportsImages: true,
    });
  });

  test("offer no levels when the entry lists none, and nothing for a model it lacks", async () => {
    const models = createModelCatalog(serving(catalog), () => 0, url);

    expect(await models.vendorModel("deepseek", "deepseek-quiet")).toEqual({
      effortLevels: null,
      defaultEffort: null,
      contextWindow: null,
      label: null,
      supportsImages: null,
    });
    expect(await models.vendorModel("deepseek", "never-heard-of")).toBeNull();
    expect(await models.vendorModel("groq", "deepseek-flash")).toBeNull();
  });

  test("matches vendor by api url and resolves unknown hosts by model name", async () => {
    const extended = {
      ...catalog,
      together: {
        api: "https://api.together.xyz/v1",
        models: {
          "meta-llama/Llama-4": {
            name: "Llama 4",
            tool_call: true,
            modalities: { input: ["text"], output: ["text"] },
            limit: { context: 131072 },
          },
        },
      },
    };
    const models = createModelCatalog(serving(extended), () => 0, url);

    expect(await models.vendorForUrl("https://api.together.xyz/v1")).toBe("together");
    expect(await models.vendorForUrl("https://api.deepseek.com/v1")).toBe("deepseek");
    expect(await models.vendorForUrl("https://my-proxy.internal/v1")).toBeNull();

    expect(await models.modelByName("deepseek/deepseek-flash:free")).toEqual({
      effortLevels: ["low", "high", "max"],
      defaultEffort: null,
      contextWindow: 1048576,
      label: "DeepSeek V4.1 Flash",
      supportsImages: true,
    });
    expect(await models.modelByName("custom-prefix/gpt-5.6")).toEqual({
      effortLevels: null,
      defaultEffort: null,
      contextWindow: 400000,
      label: null,
      supportsImages: true,
    });
    expect(await models.modelByName("totally-unknown-model")).toBeNull();
  });
});
