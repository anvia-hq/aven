import { generateCompletion, type CompletionModel } from "@anvia/core/completion";
import { resolveAgentModel } from "@aven/agents/agent-model";
import type { ModelConfig } from "@aven/agents/types";
import { THREAD_TITLE_MAX } from "@aven/protocol/threads";
import type { ChatMessage } from "@aven/protocol/types";
import { UnprocessableError } from "@aven/server-kit/errors";

import { preferencesService } from "../preferences/service";
import { googleAccessToken } from "../providers/google-auth";
import { InvalidSelectionError, resolveModel } from "../providers/resolve-model";
import type { ThreadModel } from "../providers/types";
import { serverModelsService } from "../server-models/service";
import type { ThreadExchange } from "./types";

const TITLE_TIMEOUT_MS = 30_000;
const USER_CHARS = 1500;
const ASSISTANT_CHARS = 2500;

const INSTRUCTIONS = `You name a conversation between a person and an AI software engineer.
Given the person's latest message and the engineer's reply, write a title that says what the conversation is about.
- 2 to 6 words, in the language the person wrote in.
- Name the task or the subject, for example "Fix flaky upload test" or "Rebase onto main".
- No quotes, no trailing punctuation, no prefix like "Title:".
- Use only what the messages say.
- Output only the title, nothing else.`;

const textOf = (message: ChatMessage) =>
  message.parts
    .flatMap((part) => (part.type === "text" ? [part.text] : []))
    .join("\n")
    .trim();

export function exchangeOf(messages: readonly ChatMessage[]): ThreadExchange | null {
  const asked = messages.findLastIndex((message) => message.role === "user" && textOf(message));

  if (asked === -1) return null;

  const answer = messages
    .slice(asked + 1)
    .findLast((message) => message.role === "assistant" && textOf(message));
  return {
    user: textOf(messages[asked]!).slice(0, USER_CHARS),
    assistant: answer ? textOf(answer).slice(0, ASSISTANT_CHARS) : "",
  };
}

const unquote = (text: string) => text.replace(/^["'“”‘’`]+|["'“”‘’`]+$/g, "").trim();

export function cleanTitle(raw: string) {
  const first = raw
    .split(/\r?\n/)
    .find((line) => line.trim())
    ?.trim();

  if (!first) return "";

  return unquote(unquote(first).replace(/^title:\s*/i, ""))
    .replace(/[.。]+$/, "")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, THREAD_TITLE_MAX);
}

export async function prepareTitleConfig(
  config: ModelConfig,
  accessToken: (credential: string) => Promise<string> = googleAccessToken,
): Promise<ModelConfig> {
  if (config.provider !== "vertex" || !config.apiKey) return config;

  return { ...config, apiKey: await accessToken(config.apiKey) };
}

type ModelSources = {
  small: () => Promise<ModelConfig | null>;
  userSmall?: (userId: string) => Promise<ModelConfig | null>;
  threadModel?: (userId: string, thread: ThreadModel) => Promise<ModelConfig | null>;
  own: (userId: string) => Promise<ModelConfig | null>;
};

async function tryResolve(
  userId: string,
  selection: { providerId: string; modelId?: string },
): Promise<ModelConfig | null> {
  try {
    return await resolveModel(userId, selection);
  } catch (error) {
    if (error instanceof InvalidSelectionError) return null;

    throw error;
  }
}

async function defaultUserSmall(userId: string): Promise<ModelConfig | null> {
  const settings = await preferencesService.followUps(userId);

  if (!settings.providerId) return null;

  return tryResolve(userId, {
    providerId: settings.providerId,
    modelId: settings.modelId ?? undefined,
  });
}

async function defaultThreadModel(
  userId: string,
  thread: ThreadModel,
): Promise<ModelConfig | null> {
  if (thread.agentBackend !== "native" || !thread.modelProviderId) return null;

  return tryResolve(userId, {
    providerId: thread.modelProviderId,
    modelId: thread.modelId ?? undefined,
  });
}

const defaultSources: ModelSources = {
  small: () => serverModelsService.small(),
  userSmall: defaultUserSmall,
  threadModel: defaultThreadModel,
  own: (id) => resolveModel(id),
};

export async function titleModel(
  userId: string,
  sources: ModelSources = defaultSources,
  thread?: ThreadModel,
) {
  return (
    (sources.userSmall ? await sources.userSmall(userId) : null) ??
    (await sources.small()) ??
    (thread && sources.threadModel ? await sources.threadModel(userId, thread) : null) ??
    (await sources.own(userId))
  );
}

export function createThreadTitler(
  resolveConfig: (userId: string, thread?: ThreadModel) => Promise<ModelConfig | null> = (
    userId,
    thread,
  ) => titleModel(userId, defaultSources, thread),
  modelFor: (config: ModelConfig) => Promise<CompletionModel> = async (config) =>
    resolveAgentModel(await prepareTitleConfig(config)).model,
) {
  return {
    async suggest(
      exchange: ThreadExchange,
      userId: string,
      options?: { thread?: ThreadModel; signal?: AbortSignal },
    ) {
      const config = await resolveConfig(userId, options?.thread);

      if (!config) {
        throw new UnprocessableError(
          "Add a provider or set a small model in settings, so a title can be generated",
        );
      }

      const timeout = AbortSignal.timeout(TITLE_TIMEOUT_MS);
      const abortSignal = options?.signal ? AbortSignal.any([options.signal, timeout]) : timeout;
      let title = "";
      try {
        const model = await modelFor(config);
        const { text } = await generateCompletion({
          model,
          prompt: [
            `Person: ${exchange.user}`,
            exchange.assistant ? `Engineer: ${exchange.assistant}` : "Engineer: (no reply yet)",
          ].join("\n\n"),
          instructions: INSTRUCTIONS,
          retries: false,
          abortSignal,
        });
        title = cleanTitle(text);
      } catch (error) {
        console.error("Could not generate a thread title:", error);
      }

      if (!title) {
        throw new UnprocessableError("The title could not be generated. Try again in a moment");
      }

      return title;
    },
  };
}

export const threadTitler = createThreadTitler();
