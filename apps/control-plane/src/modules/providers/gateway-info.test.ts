import { afterAll, describe, expect, test } from "bun:test";

import { createGatewayInfo } from "./gateway-info";

const allowedBefore = process.env.PROVIDER_ALLOWED_HOSTS;
process.env.PROVIDER_ALLOWED_HOSTS = "gw.test";
afterAll(() => {
  if (allowedBefore === undefined) delete process.env.PROVIDER_ALLOWED_HOSTS;
  else process.env.PROVIDER_ALLOWED_HOSTS = allowedBefore;
});

const info = (...models: { name: string; info: Record<string, unknown> }[]) => ({
  data: models.map(({ name, info }) => ({ model_name: name, model_info: info })),
});

function gateway(body: unknown, status = 200) {
  const calls: { url: string; authorization?: string }[] = [];
  const fetch = async (url: string, init: RequestInit) => {
    calls.push({ url, authorization: (init.headers as Record<string, string>).authorization });
    return new Response(JSON.stringify(body), { status });
  };
  return { fetch, calls };
}

function serving(answers: { info?: unknown; models?: unknown }) {
  const calls: string[] = [];
  const fetch = async (url: string) => {
    calls.push(url);
    const answer = url.endsWith("/model/info") ? answers.info : answers.models;
    return answer === undefined
      ? new Response("not found", { status: 404 })
      : Response.json(answer);
  };
  return { fetch, calls };
}

describe("a gateway's context window", () => {
  test("reads max_input_tokens of the model from /model/info, with the provider's key", async () => {
    const { fetch, calls } = gateway(
      info(
        { name: "other", info: { max_input_tokens: 1000 } },
        { name: "muse", info: { max_input_tokens: 128000, max_tokens: 4096 } },
      ),
    );

    const model = await createGatewayInfo({ fetch })("https://gw.test/v1/", "sk-1", "muse");

    expect(model?.contextWindow).toBe(128000);
    expect(calls).toEqual([{ url: "https://gw.test/v1/model/info", authorization: "Bearer sk-1" }]);
  });

  test("knows nothing of a model it does not list, or lists without an input limit", async () => {
    const { fetch } = gateway(
      info(
        { name: "muse", info: { max_input_tokens: 32000 } },
        { name: "writer", info: { max_tokens: 4096, max_output_tokens: 4096 } },
      ),
    );
    const model = createGatewayInfo({ fetch });

    expect((await model("https://gw.test/v1", undefined, "muse"))?.contextWindow).toBe(32000);
    expect(await model("https://gw.test/v1", undefined, "missing")).toBeNull();
    expect((await model("https://gw.test/v1", undefined, "writer"))?.contextWindow).toBeNull();
  });

  test("says nothing when the gateway refuses, fails or answers with something else", async () => {
    const refused = gateway({ error: "no" }, 401);
    const odd = gateway({ data: "nope" });
    const down = async () => {
      throw new Error("connection refused");
    };

    expect(await createGatewayInfo(refused)("https://gw.test/v1", "k", "muse")).toBeNull();
    expect(await createGatewayInfo(odd)("https://gw.test/v1", "k", "muse")).toBeNull();
    expect(await createGatewayInfo({ fetch: down })("https://gw.test/v1", "k", "muse")).toBeNull();
  });

  test("asks once an hour, once for all the models of a gateway", async () => {
    let time = 0;
    const { fetch, calls } = gateway(
      info(
        { name: "muse", info: { max_input_tokens: 8000 } },
        { name: "spark", info: { max_input_tokens: 4000 } },
      ),
    );
    const model = createGatewayInfo({ fetch, now: () => time });

    await model("https://gw.test/v1", "k", "muse");
    await model("https://gw.test/v1", "k", "spark");
    await model("https://gw.test/v1", "k", "muse");
    expect(calls).toHaveLength(1);

    time = 61 * 60 * 1000;
    await model("https://gw.test/v1", "k", "muse");
    expect(calls).toHaveLength(2);
  });

  test("does not remember a failure: the next ask tries the gateway again", async () => {
    let up = false;
    const fetch = async () =>
      up
        ? Response.json(info({ name: "muse", info: { max_input_tokens: 8000 } }))
        : new Response("down", { status: 503 });
    const model = createGatewayInfo({ fetch });

    expect(await model("https://gw.test/v1", "k", "muse")).toBeNull();
    up = true;
    expect((await model("https://gw.test/v1", "k", "muse"))?.contextWindow).toBe(8000);
  });

  test("models asked for at the same moment share one request", async () => {
    const { fetch, calls } = gateway(
      info(
        { name: "muse", info: { max_input_tokens: 8000 } },
        { name: "spark", info: { max_input_tokens: 4000 } },
      ),
    );
    const model = createGatewayInfo({ fetch });

    await Promise.all(["muse", "spark", "muse"].map((id) => model("https://gw.test/v1", "k", id)));

    expect(calls).toHaveLength(1);
  });

  test("does not hand one key's answer to another", async () => {
    const { fetch, calls } = gateway(info({ name: "muse", info: { max_input_tokens: 8000 } }));
    const model = createGatewayInfo({ fetch });

    await model("https://gw.test/v1", "key-a", "muse");
    await model("https://gw.test/v1", "key-b", "muse");

    expect(calls.map((call) => call.authorization)).toEqual(["Bearer key-a", "Bearer key-b"]);
  });
});

describe("a gateway's reasoning effort levels", () => {
  const levels = ["minimal", "low", "medium", "high", "xhigh", "max"];

  test("are the ones it lists for a model that supports an effort", async () => {
    const { fetch } = gateway(
      info({
        name: "muse",
        info: { supports_reasoning_effort: true, reasoning_effort_levels: levels },
      }),
    );

    expect(
      (await createGatewayInfo({ fetch })("https://gw.test/v1", "k", "muse"))?.effortLevels,
    ).toEqual(levels);
  });

  test("are none when the model does not support an effort, or lists no levels", async () => {
    const { fetch } = gateway(
      info(
        { name: "plain", info: { supports_reasoning: true } },
        {
          name: "off",
          info: { supports_reasoning_effort: false, reasoning_effort_levels: levels },
        },
        { name: "empty", info: { supports_reasoning_effort: true, reasoning_effort_levels: [] } },
        {
          name: "odd",
          info: { supports_reasoning_effort: true, reasoning_effort_levels: [1, ""] },
        },
      ),
    );
    const model = createGatewayInfo({ fetch });

    for (const name of ["plain", "off", "empty", "odd"]) {
      expect((await model("https://gw.test/v1", "k", name))?.effortLevels).toBeNull();
    }
  });
});

describe("a vendor's own model listing", () => {
  const listing = {
    data: [
      {
        id: "deepseek-flash",
        name: "DeepSeek-V4.1-Flash",
        context_window: 1048576,
        effort: { supported_levels: ["low", "high", "max"], default_level: "high" },
      },
      { id: "plain", name: "Plain" },
      { id: "odd", effort: { supported_levels: ["low"], default_level: "max" } },
    ],
  };

  test("is read when the address answers no /model/info", async () => {
    const { fetch, calls } = serving({ models: listing });

    const model = await createGatewayInfo({ fetch })("https://gw.test", "sk-1", "deepseek-flash");

    expect(model).toEqual({
      contextWindow: 1048576,
      effortLevels: ["low", "high", "max"],
      effortKnown: true,
      defaultEffort: "high",
      label: "DeepSeek-V4.1-Flash",
      supportsImages: null,
    });
    expect(calls).toEqual(["https://gw.test/model/info", "https://gw.test/models"]);
  });

  test("a model it lists without a word on reasoning is not a model without it", async () => {
    const { fetch } = serving({ models: listing });

    const model = await createGatewayInfo({ fetch })("https://gw.test", undefined, "plain");

    expect(model).toEqual({
      contextWindow: null,
      effortLevels: null,
      effortKnown: false,
      defaultEffort: null,
      label: "Plain",
      supportsImages: null,
    });
  });

  test("keeps a default effort only among the levels it lists", async () => {
    const { fetch } = serving({ models: listing });

    expect(
      (await createGatewayInfo({ fetch })("https://gw.test", undefined, "odd"))?.defaultEffort,
    ).toBeNull();
  });

  test("gives way to /model/info, which is asked once for the whole gateway", async () => {
    const { fetch, calls } = serving({
      info: info({ name: "muse", info: { max_input_tokens: 8000 } }),
      models: listing,
    });

    expect(
      (await createGatewayInfo({ fetch })("https://gw.test", undefined, "muse"))?.label,
    ).toBeNull();
    expect(calls).toEqual(["https://gw.test/model/info"]);
  });

  test("reads context_length, max_model_len, top_provider.context_length, max_input_tokens, and vision", async () => {
    const { fetch } = serving({
      models: {
        data: [
          {
            id: "openrouter/model",
            context_length: 200000,
            architecture: { input_modalities: ["text", "image"] },
          },
          { id: "vllm/model", max_model_len: 32768 },
          { id: "top/model", top_provider: { context_length: 65536 } },
          { id: "litellm/model", max_input_tokens: 16384, modalities: { input: ["text"] } },
        ],
      },
    });
    const probe = createGatewayInfo({ fetch });

    expect(await probe("https://gw.test", undefined, "openrouter/model")).toMatchObject({
      contextWindow: 200000,
      supportsImages: true,
    });
    expect((await probe("https://gw.test", undefined, "vllm/model"))?.contextWindow).toBe(32768);
    expect((await probe("https://gw.test", undefined, "top/model"))?.contextWindow).toBe(65536);
    expect(await probe("https://gw.test", undefined, "litellm/model")).toMatchObject({
      contextWindow: 16384,
      supportsImages: false,
    });
  });
});
