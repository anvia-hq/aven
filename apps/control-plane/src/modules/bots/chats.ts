import { BOT_MAX_HOPS } from "@aven/protocol/bots";

import { prepareAttachments, type AttachmentBody } from "@aven/server-kit/attachments";
import { orNotFound, UnprocessableError } from "@aven/server-kit/errors";
import { botRunChoice } from "../providers/bot-run-choice";
import { assertSeesImages, environmentModel } from "../providers/resolve-model";
import type { BotRunner } from "./runner";
import { botsService } from "./service";
import type { BotLetter, BotWakeHooks } from "./types";
import type { Bot, BotEvent, BotSent } from "@aven/protocol/types";
import type { BotRunChoice } from "../providers/types";

const GREETING =
  "You were just created. Introduce yourself to the person now: a short hello, who you are, and what you can do for them, in one or two short messages. You may end with one easy question to get started. Do not mention this note.";

async function choiceOf(userId: string, bot: Bot): Promise<BotRunChoice> {
  const choice = await botRunChoice(userId, bot);

  if (choice.backend === "native" && !choice.model)
    return { backend: "native", model: environmentModel() };

  return choice;
}

export const createBotChats = (runner: BotRunner) => ({
  async send(
    userId: string,
    botId: string,
    text: string,
    files: readonly AttachmentBody[] = [],
    quote?: string,
  ) {
    const bot = orNotFound(await botsService.get(userId, botId), "Bot not found");
    const attachments = prepareAttachments(files);
    const choice = await choiceOf(userId, bot);

    if (attachments.some((file) => file.image)) await assertSeesImages(choice.model ?? null);

    await runner.send(bot, userId, text, choice, attachments, quote);
    await botsService.answerQuestion(bot.id);
    await botsService.markRead(userId, bot.id);
  },

  async deliver({
    userId,
    from,
    hops,
    handle,
    text,
    relaysPersonsWord,
  }: BotLetter): Promise<BotSent> {
    const target = await botsService.getByHandle(userId, handle);

    if (!target) {
      throw new UnprocessableError(`No bot with the handle "${handle}". Use list_bots, or "user".`);
    }

    if (target.id === from.id) throw new UnprocessableError("A bot cannot message itself");

    if (hops + 1 > BOT_MAX_HOPS) {
      throw new UnprocessableError(
        "Too many bot-to-bot messages in a row. Message the person instead.",
      );
    }

    await runner.deliver({
      bot: target,
      userId,
      from,
      text,
      hops: hops + 1,
      relaysPersonsWord,
      choice: await choiceOf(userId, target),
    });
    runner.note(from.id, "bot", text, {
      id: target.id,
      name: target.name,
      handle: target.handle,
      direction: "to",
    });

    if (relaysPersonsWord) await botsService.answerQuestion(target.id);

    return { handle: target.handle, name: target.name };
  },

  async remove(userId: string, botId: string) {
    const bot = orNotFound(await botsService.get(userId, botId), "Bot not found");

    if (bot.isMain) throw new UnprocessableError("The main bot cannot be deleted");

    await runner.forget(bot.id, userId);
    orNotFound(await botsService.remove(userId, bot.id), "Bot not found");
    return bot;
  },

  async greet(userId: string, botId: string, hops: number) {
    const bot = orNotFound(await botsService.get(userId, botId), "Bot not found");
    await runner.wake(bot, userId, GREETING, hops, await choiceOf(userId, bot));
  },

  async fire(
    userId: string,
    botId: string,
    note: string,
    aboutThread?: string,
    hooks?: BotWakeHooks,
  ) {
    const bot = orNotFound(await botsService.get(userId, botId), "Bot not found");
    await runner.wake(bot, userId, note, 0, await choiceOf(userId, bot), aboutThread, hooks);
  },

  working: (userId: string, signal: AbortSignal) => runner.working(userId, signal),

  async *events(
    userId: string,
    botId: string,
    signal: AbortSignal,
  ): AsyncGenerator<BotEvent | null> {
    orNotFound(await botsService.get(userId, botId), "Bot not found");
    yield* runner.events(botId, userId, signal);
  },
});
