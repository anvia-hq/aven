import type { MemoryStore } from "@anvia/core";
import { botMessagesToChat } from "@aven/agents/bot-projection";
import {
  applyBotEvent,
  BOT_REACTIONS_MAX,
  incomingMessageId,
  botMessagePrompt,
  botNote,
  botPrompt,
  isTyping,
  personPrompt,
  sentMessageId,
} from "@aven/protocol/bots";

import { withoutBytes } from "@aven/server-kit/attachments";
import {
  ConflictError,
  describeError,
  UnavailableError,
  UnprocessableError,
} from "@aven/server-kit/errors";
import { followStream } from "@aven/server-kit/event-stream";
import type {
  BotDelivery,
  BotReplier,
  BotReplyInput,
  BotSaid,
  BotSettled,
  BotWakeHooks,
} from "./types";
import type { BotRunChoice } from "../providers/types";
import type {
  Bot,
  BotChatMessage,
  BotChatPeer,
  BotChatQuote,
  BotEvent,
  BotReacted,
  RunAttachment,
} from "@aven/protocol/types";

const PING_MS = 5_000;

const MAX_PENDING = 5;

type ReplyRequest = Omit<
  BotReplyInput,
  "say" | "ask" | "react" | "activity" | "signal" | "prompt"
> &
  BotWakeHooks;

type AnswerRequest = ReplyRequest & { prompt: string };

type Shown = Pick<BotChatMessage, "text" | "peer" | "attachments"> & { quoteId?: string };

type Channel = {
  botId: string;
  userId: string;
  messages: BotChatMessage[];
  typing: boolean;
  activity: string | null;
  pending: number;
  tail: Promise<void>;
  subscribers: Set<(event: BotEvent) => void>;
  loaded: Promise<void>;
};

export class BotRunner {
  #channels = new Map<string, Channel>();
  #watchers = new Map<string, Set<() => void>>();
  #store: MemoryStore;
  #replier: BotReplier;
  #settled?: BotSettled;
  #said?: BotSaid;
  #shutdown = new AbortController();
  #defaultRuntime?: (userId: string) => Promise<string | null>;

  constructor(deps: {
    store: MemoryStore;
    replier: BotReplier;
    defaultRuntime?: (userId: string) => Promise<string | null>;
    settled?: BotSettled;
    said?: BotSaid;
  }) {
    this.#store = deps.store;
    this.#replier = deps.replier;
    this.#defaultRuntime = deps.defaultRuntime;
    this.#settled = deps.settled;
    this.#said = deps.said;
  }

  async send(
    bot: Bot,
    userId: string,
    text: string,
    choice: BotRunChoice,
    attachments: RunAttachment[] = [],
    quoteId?: string,
  ) {
    await this.#enqueue({
      bot,
      userId,
      choice,
      body: personPrompt(text),
      attachments,
      hops: 0,
      onPersonsWord: true,
      shown: { text, attachments: attachments.map(withoutBytes), quoteId },
    });
  }

  async deliver({ bot, userId, from, text, hops, relaysPersonsWord, choice }: BotDelivery) {
    const peer = { id: from.id, name: from.name, handle: from.handle };
    await this.#enqueue({
      bot,
      userId,
      choice,
      body: botPrompt(from.handle, text),
      hops,
      onPersonsWord: relaysPersonsWord,
      shown: { text, peer: { ...peer, direction: "from" } },
    });
  }

  async wake(
    bot: Bot,
    userId: string,
    note: string,
    hops: number,
    choice: BotRunChoice,
    aboutThread?: string,
    hooks?: BotWakeHooks,
  ) {
    await this.#enqueue({
      bot,
      userId,
      choice,
      body: botNote(note),
      hops,
      onPersonsWord: false,
      aboutThread,
      shown: null,
      ...hooks,
    });
  }

  note(botId: string, role: BotChatMessage["role"], text: string, peer: BotChatPeer) {
    const channel = this.#channels.get(botId);

    if (channel) this.#say(channel, role, text, { peer });
  }

  async #placed(userId: string, bot: Bot): Promise<Bot> {
    if (!bot.hasComputer || bot.runtimeId || !this.#defaultRuntime) return bot;

    const runtimeId = await this.#defaultRuntime(userId);
    return runtimeId ? { ...bot, runtimeId } : bot;
  }

  async #enqueue(input: ReplyRequest & { body: string; shown: Shown | null }) {
    const { shown, body, ...placed } = input;
    const reply = { ...placed, bot: await this.#placed(placed.userId, placed.bot) };
    this.#replier.ready(reply.choice, reply.bot);
    const channel = await this.#open(reply.bot.id, reply.userId);

    if (channel.pending >= MAX_PENDING) {
      throw new ConflictError("The bot has a lot to answer already; give it a moment");
    }

    const id = incomingMessageId(
      channel.messages.filter((message) => message.role === "user").length,
    );
    const quoted = shown?.quoteId ? this.#quotedOf(channel, shown.quoteId) : undefined;

    if (shown?.quoteId && !quoted) {
      throw new UnprocessableError("That message is not in this chat, so it cannot be quoted");
    }

    this.#channels.set(reply.bot.id, channel);

    if (shown) {
      this.#say(channel, "user", shown.text, {
        peer: shown.peer,
        attachments: shown.attachments,
        quote: quoted,
      });
    }

    channel.pending += 1;

    if (channel.pending === 1) this.#emit(channel, { type: "typing", typing: true });

    const prompt = shown ? botMessagePrompt(id, body, quoted) : body;
    channel.tail = channel.tail.then(() => this.#reply({ ...reply, prompt }, channel));
  }

  async *events(
    botId: string,
    userId: string,
    signal: AbortSignal,
  ): AsyncGenerator<BotEvent | null> {
    const channel = await this.#open(botId, userId);
    yield* this.#follow<BotEvent>(
      (listener) => {
        channel.subscribers.add(listener);
        return () => {
          channel.subscribers.delete(listener);
          this.#release(botId, channel);
        };
      },
      {
        type: "snapshot",
        messages: channel.messages,
        typing: channel.typing,
        activity: channel.activity ?? undefined,
      },
      signal,
    );
  }

  busy(botId: string) {
    return (this.#channels.get(botId)?.pending ?? 0) >= MAX_PENDING;
  }

  async forget(botId: string, userId: string) {
    if (!this.isIdle(botId))
      throw new ConflictError("The bot is working; try again when it is done");

    await this.#store.clear({ scope: this.#scope(botId, userId) });
    this.#channels.delete(botId);
  }

  isIdle(botId: string) {
    return (this.#channels.get(botId)?.pending ?? 0) === 0;
  }

  workingOf(userId: string) {
    return [...this.#channels.values()].flatMap((channel) =>
      channel.userId === userId && channel.typing ? [channel.botId] : [],
    );
  }

  isWatching(userId: string) {
    return this.#watchers.has(userId);
  }

  working(userId: string, signal: AbortSignal): AsyncGenerator<string[] | null> {
    return this.#follow<string[]>(
      (listener) => {
        const watcher = () => listener(this.workingOf(userId));
        const watchers = this.#watchers.get(userId) ?? new Set();
        watchers.add(watcher);
        this.#watchers.set(userId, watchers);
        return () => {
          watchers.delete(watcher);

          if (watchers.size === 0) this.#watchers.delete(userId);
        };
      },
      this.workingOf(userId),
      signal,
    );
  }

  #follow<T>(
    attach: (listener: (item: T) => void) => () => void,
    first: T,
    signal: AbortSignal,
  ): AsyncGenerator<T | null> {
    return followStream({
      attach,
      initial: () => first,
      signal,
      pingMs: PING_MS,
    });
  }

  dispose() {
    this.#shutdown.abort(new Error("Shutting down"));
  }

  #scope(botId: string, userId: string) {
    return { sessionId: botId, userId };
  }

  async #open(botId: string, userId: string) {
    let channel = this.#channels.get(botId);

    if (!channel) {
      const made: Channel = {
        botId,
        userId,
        messages: [],
        typing: false,
        activity: null,
        pending: 0,
        tail: Promise.resolve(),
        subscribers: new Set(),
        loaded: Promise.resolve(),
      };
      made.loaded = this.#store.load({ scope: this.#scope(botId, userId) }).then((history) => {
        made.messages = botMessagesToChat(history);
      });
      this.#channels.set(botId, made);
      channel = made;
    }

    try {
      await channel.loaded;
    } catch (error) {
      this.#channels.delete(botId);
      console.warn(`Could not load the chat of bot ${botId}:`, error);
      throw new UnavailableError("The chat could not be loaded; try again shortly");
    }
    return channel;
  }

  #release(botId: string, channel: Channel) {
    if (channel.subscribers.size === 0 && channel.pending === 0) this.#channels.delete(botId);
  }

  #say(
    channel: Channel,
    role: BotChatMessage["role"],
    text: string,
    {
      peer,
      questions,
      attachments,
      artifacts,
      ui,
      quote,
    }: Pick<BotChatMessage, "peer" | "questions" | "attachments" | "artifacts" | "ui"> & {
      quote?: BotChatQuote;
    } = {},
  ) {
    const message: BotChatMessage = {
      id:
        role === "user"
          ? incomingMessageId(channel.messages.filter((each) => each.role === "user").length)
          : sentMessageId(channel.messages.filter((each) => each.role === "bot").length),
      role,
      text,
    };

    if (peer) message.peer = peer;

    if (questions) message.questions = questions;

    if (attachments?.length) message.attachments = attachments;

    if (artifacts?.length) message.artifacts = artifacts;

    if (ui) message.ui = ui;

    if (quote) message.quote = quote;

    if (role === "bot") this.#said?.(channel.botId, Boolean(questions?.length));

    this.#emit(channel, { type: "message", message });
  }

  #quotedOf(channel: Channel, id: string): BotChatQuote | undefined {
    const quoted = channel.messages.find((message) => message.id === id);

    if (!quoted) return undefined;

    return quoted.peer
      ? { id: quoted.id, role: quoted.role, text: quoted.text, peer: quoted.peer }
      : { id: quoted.id, role: quoted.role, text: quoted.text };
  }

  #react(channel: Channel, messageId: string, emoji: string): BotReacted {
    const target = channel.messages.find((message) => message.id === messageId);

    if (!target) {
      throw new UnprocessableError(
        `There is no message ${messageId} in this chat; react by its id`,
      );
    }

    const reactions = target.reactions ?? [];

    if (reactions.includes(emoji)) return { messageId };

    if (reactions.length >= BOT_REACTIONS_MAX) {
      throw new UnprocessableError(`That message has ${BOT_REACTIONS_MAX} reactions already`);
    }

    this.#emit(channel, { type: "reaction", messageId, emoji });
    return { messageId };
  }

  #emit(channel: Channel, event: BotEvent) {
    channel.messages = applyBotEvent(channel.messages, event);
    const working = channel.typing;
    channel.typing = isTyping(channel.typing, event);

    if (event.type === "activity") channel.activity = event.label;

    if (!channel.typing) channel.activity = null;

    for (const subscriber of channel.subscribers) subscriber(event);

    if (channel.typing !== working) {
      for (const watcher of this.#watchers.get(channel.userId) ?? []) watcher();
    }
  }

  async #afterReply(input: AnswerRequest, channel: Channel, ok: boolean, error?: string) {
    if (!this.#settled || channel.pending !== 1 || this.#shutdown.signal.aborted) return;

    const { bot, userId, prompt } = input;
    await this.#settled({ userId, botId: bot.id, prompt, ok, error }).catch((err: unknown) => {
      console.warn(`The goal of bot ${bot.id} could not go on:`, describeError(err));
    });
  }

  async #reply(input: AnswerRequest, channel: Channel) {
    const { bot } = input;
    let ok = false;
    let errorMessage: string | undefined;
    try {
      if (input.stillRelevant) {
        const keep = await Promise.resolve(input.stillRelevant()).catch((error: unknown) => {
          console.warn(
            `Could not check whether a note for bot ${bot.id} is still relevant:`,
            error,
          );
          return false;
        });

        if (!keep) {
          ok = true;
          return;
        }
      }

      await this.#replier.answer({
        ...input,
        say: (text, quoteId, files, ui) =>
          this.#say(channel, "bot", text, {
            quote: quoteId ? this.#quotedOf(channel, quoteId) : undefined,
            artifacts: files,
            ui,
          }),
        ask: (questions) =>
          this.#say(channel, "bot", questions.map((question) => question.text).join("\n"), {
            questions,
          }),
        react: (messageId, emoji) => this.#react(channel, messageId, emoji),
        activity: (label) => {
          if (channel.typing && channel.activity !== label) {
            this.#emit(channel, { type: "activity", label });
          }
        },
        signal: this.#shutdown.signal,
      });
      ok = true;
    } catch (failure) {
      errorMessage = describeError(failure);

      if (!this.#shutdown.signal.aborted) {
        console.warn(`Bot ${bot.id} could not reply:`, failure);
        this.#emit(channel, { type: "error", message: errorMessage });
      }
    } finally {
      if (input.onSettled && !this.#shutdown.signal.aborted) {
        await Promise.resolve(input.onSettled({ ok, error: errorMessage })).catch(
          (err: unknown) => {
            console.warn(`Could not record reply outcome for bot ${bot.id}:`, describeError(err));
          },
        );
      }

      await this.#afterReply(input, channel, ok, errorMessage);
      channel.pending -= 1;

      if (channel.pending === 0) this.#emit(channel, { type: "typing", typing: false });

      this.#release(bot.id, channel);
    }
  }
}
