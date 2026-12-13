import { describe, expect, test } from "bun:test";

import { Usage, type CompletionModel } from "@anvia/core/completion";
import type { ModelConfig } from "@aven/agents/types";
import type { ChatMessage } from "@aven/protocol/types";
import { UnprocessableError } from "@aven/server-kit/errors";

import type { ThreadModel } from "../providers/types";
import {
  cleanTitle,
  createThreadTitler,
  exchangeOf,
  prepareTitleConfig,
  titleModel,
} from "./title";

const user = (text: string): ChatMessage => ({
  id: `u-${text}`,
  role: "user",
  parts: [{ type: "text", text }],
});

const assistant = (...parts: ChatMessage["parts"]): ChatMessage => ({
  id: `a-${parts.length}`,
  role: "assistant",
  parts,
});

const plainModel = (completion: CompletionModel["completion"]): CompletionModel => ({
  provider: "test",
  modelId: "test-model",
  capabilities: {
    streaming: false,
    tools: false,
    toolChoice: false,
    forcedToolChoice: false,
    imageInput: false,
    documentInput: false,
    outputSchema: false,
    reasoning: false,
  },
  completion,
});

describe("exchangeOf", () => {
  test("is the latest user message and the reply that follows it", () => {
    const messages = [
      user("first question"),
      assistant({ type: "text", text: "first answer" }),
      user("rebase on main"),
      assistant({ type: "reasoning", text: "thinking" }, { type: "text", text: "Done, rebased." }),
    ];
    expect(exchangeOf(messages)).toEqual({ user: "rebase on main", assistant: "Done, rebased." });
  });

  test("keeps the question when the agent has not answered yet", () => {
    expect(exchangeOf([user("one"), assistant({ type: "text", text: "a" }), user("two")])).toEqual({
      user: "two",
      assistant: "",
    });
  });

  test("ignores tool and reasoning parts, and gives nothing for a thread with no message", () => {
    expect(exchangeOf([])).toBeNull();
    expect(exchangeOf([assistant({ type: "text", text: "hello" })])).toBeNull();
  });

  test("cuts very long messages", () => {
    const found = exchangeOf([
      user("x".repeat(5000)),
      assistant({ type: "text", text: "y".repeat(9000) }),
    ]);
    expect(found!.user.length).toBeLessThan(2000);
    expect(found!.assistant.length).toBeLessThan(3000);
  });
});

describe("cleanTitle", () => {
  test("drops quotes, a Title: prefix, trailing dots and extra space", () => {
    expect(cleanTitle('  "Title: Fix  the flaky test."  ')).toBe("Fix the flaky test");
    expect(cleanTitle("“Rebase onto main”")).toBe("Rebase onto main");
  });

  test("takes only the first non-empty line and rejects empty or punctuation-only output", () => {
    expect(cleanTitle("\n  Fix upload race.\nSome extra explanation.")).toBe("Fix upload race");
    expect(cleanTitle("   \n  ")).toBe("");
    expect(cleanTitle('"".')).toBe("");
  });
});

describe("prepareTitleConfig", () => {
  test("exchanges Vertex AI credentials for an access token", async () => {
    const seen: string[] = [];
    const prepared = await prepareTitleConfig(
      { provider: "vertex", modelId: "google/gemini-2.5-flash", apiKey: "service-account-json" },
      async (credential) => {
        seen.push(credential);
        return "minted-token";
      },
    );
    expect(seen).toEqual(["service-account-json"]);
    expect(prepared.apiKey).toBe("minted-token");
  });

  test("leaves non-Vertex configs untouched", async () => {
    const config: ModelConfig = { provider: "anthropic", modelId: "claude-haiku-5-5", apiKey: "k" };
    const prepared = await prepareTitleConfig(config, async () => {
      throw new Error("should not be called");
    });
    expect(prepared).toBe(config);
  });
});

describe("createThreadTitler", () => {
  test("says so when there is neither a small model nor a provider of the person's own", async () => {
    const titler = createThreadTitler(async () => null);
    await expect(titler.suggest({ user: "hi", assistant: "" }, "u1")).rejects.toBeInstanceOf(
      UnprocessableError,
    );
  });

  test("generates and cleans a title from plain text without requiring tool calls", async () => {
    const config: ModelConfig = { provider: "anthropic", modelId: "claude-haiku-5-5" };
    const titler = createThreadTitler(
      async () => config,
      async () =>
        plainModel(async () => ({
          choice: [{ type: "text", text: '  "Title: Fix flaky upload test."\nExtra line' }],
          usage: Usage.empty(),
          finishReason: "stop",
          rawResponse: {},
        })),
    );
    expect(await titler.suggest({ user: "Fix flaky upload test", assistant: "Done." }, "u1")).toBe(
      "Fix flaky upload test",
    );
  });

  test("fails with UnprocessableError when completion throws or returns blank text", async () => {
    const config: ModelConfig = { provider: "openai", modelId: "gpt-5.4-mini" };
    const silenced = console.error;
    console.error = () => undefined;
    try {
      const failing = createThreadTitler(
        async () => config,
        async () =>
          plainModel(async () => {
            throw new Error("provider boom");
          }),
      );
      await expect(failing.suggest({ user: "hi", assistant: "" }, "u1")).rejects.toThrow(
        "The title could not be generated. Try again in a moment",
      );

      const blank = createThreadTitler(
        async () => config,
        async () =>
          plainModel(async () => ({
            choice: [{ type: "text", text: "   \n  " }],
            usage: Usage.empty(),
            finishReason: "stop",
            rawResponse: {},
          })),
      );
      await expect(blank.suggest({ user: "hi", assistant: "" }, "u1")).rejects.toThrow(
        "The title could not be generated. Try again in a moment",
      );
    } finally {
      console.error = silenced;
    }
  });
  test("forwards the thread model to resolveConfig and converts modelFor errors into UnprocessableError", async () => {
    const config: ModelConfig = { provider: "vertex", modelId: "gemini-2.5-flash" };
    const thread: ThreadModel = {
      agentBackend: "native",
      modelProviderId: "p-thread",
      modelId: "gemini-2.5-flash",
      reasoningEffort: null,
    };
    const seen: (ThreadModel | undefined)[] = [];
    const silenced = console.error;
    console.error = () => undefined;
    try {
      const titler = createThreadTitler(
        async (_userId, given) => {
          seen.push(given);
          return config;
        },
        async () => {
          throw new Error("vertex token failed");
        },
      );
      await expect(
        titler.suggest({ user: "Fix auth", assistant: "" }, "u1", { thread }),
      ).rejects.toThrow("The title could not be generated. Try again in a moment");
      expect(seen).toEqual([thread]);
    } finally {
      console.error = silenced;
    }
  });
});

describe("titleModel", () => {
  const small: ModelConfig = { provider: "openai", modelId: "small" };
  const userSmall: ModelConfig = { provider: "gemini", modelId: "user-small" };
  const threadCfg: ModelConfig = { provider: "openai", modelId: "thread-model" };
  const own: ModelConfig = { provider: "anthropic", modelId: "big" };
  const thread: ThreadModel = {
    agentBackend: "native",
    modelProviderId: "p1",
    modelId: "thread-model",
    reasoningEffort: null,
  };

  test("prefers the user's explicit small model over the server's small model", async () => {
    const asked: string[] = [];
    const found = await titleModel(
      "u1",
      {
        userSmall: async () => userSmall,
        small: async () => {
          asked.push("small");
          return small;
        },
        own: async (id) => {
          asked.push(id);
          return own;
        },
      },
      thread,
    );
    expect(found).toBe(userSmall);
    expect(asked).toEqual([]);
  });

  test("falls back from user small model to server small model, thread model, then own model", async () => {
    expect(
      await titleModel(
        "u1",
        {
          userSmall: async () => null,
          small: async () => small,
          threadModel: async () => threadCfg,
          own: async () => own,
        },
        thread,
      ),
    ).toBe(small);

    expect(
      await titleModel(
        "u1",
        {
          userSmall: async () => null,
          small: async () => null,
          threadModel: async () => threadCfg,
          own: async () => own,
        },
        thread,
      ),
    ).toBe(threadCfg);

    const askedThread: string[] = [];
    expect(
      await titleModel("u1", {
        userSmall: async () => null,
        small: async () => null,
        threadModel: async (id) => {
          askedThread.push(id);
          return threadCfg;
        },
        own: async () => own,
      }),
    ).toBe(own);
    expect(askedThread).toEqual([]);
  });

  test("falls back to the person's own model when no small model is set", async () => {
    const found = await titleModel("u1", { small: async () => null, own: async () => own });
    expect(found).toBe(own);
  });

  test("is nothing when neither exists", async () => {
    expect(await titleModel("u1", { small: async () => null, own: async () => null })).toBeNull();
  });
});
