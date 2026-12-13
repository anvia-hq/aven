import { cn } from "cn";
import { useEffect, useMemo, useState } from "react";

import { Message } from "@aven/ui/message";
import { GenerativeUiHostContext } from "@/modules/generative-ui/hooks/use-generative-ui-host";
import { useTextSize } from "@/modules/theme/hooks/use-text-size";
import { RiseIn } from "@/modules/threads/components/rise-in";
import { useElementHeight } from "@/modules/threads/hooks/use-element-height";
import { useScrollToBottom } from "@/modules/threads/hooks/use-scroll-to-bottom";

import { chatItems } from "../activity";
import { isOpen } from "../questions";
import { quoteAuthor, quoteOf } from "../quote";
import { useBots } from "../hooks/use-bots";
import type { AttachmentUpload } from "@/modules/threads/types";
import type { Bot, BotChatMessage, BotChatQuote, BotChatState } from "../types";
import { BotComposer } from "./bot-composer";
import { BotActivity } from "./bot-activity";
import { BotAvatar } from "./bot-avatar";
import { BotChatBubble, isPersons } from "./bot-chat-bubble";
import { BotQuestionForm } from "./bot-question-form";
import { ProviderKeyForm } from "./provider-key-form";

export function BotChat({
  bot,
  chat,
  openArtifact,
  onOpenArtifact,
}: {
  bot: Bot;
  chat: BotChatState;
  openArtifact: string | undefined;
  onOpenArtifact: (name: string) => void;
}) {
  const { messages, pending, handoffs, arrived, typing, activity, error, send } = chat;
  const { bots } = useBots();
  const textSize = useTextSize("bot");
  const items = useMemo(() => chatItems([...messages, ...pending]), [messages, pending]);
  const sending = useMemo(() => new Set(pending.map(({ id }) => id)), [pending]);
  const scroll = useScrollToBottom(messages.length + pending.length, pending.length);
  const { source: composer, target: conversation } = useElementHeight<
    HTMLDivElement,
    HTMLDivElement
  >("--composer-height", true);
  const [quoting, setQuoting] = useState<BotChatQuote | null>(null);

  useEffect(() => setQuoting(null), [bot.id]);

  const onSend = async (text: string, files: AttachmentUpload[] = []) => {
    const sent = await send(text, files, quoting ?? undefined);

    if (sent) setQuoting(null);

    return sent;
  };
  const uiHost = useMemo(
    () => ({
      canInteract: true,
      onSendMessage: (prompt: string) => send(prompt, []),
    }),
    [send],
  );

  return (
    <div className="flex min-h-0 min-w-0 flex-1 flex-col">
      <div ref={conversation} className="relative min-h-0 flex-1">
        <div ref={scroll} className="h-full overflow-y-auto" style={textSize.style}>
          <GenerativeUiHostContext value={uiHost}>
            <div className="mx-auto flex max-w-4xl flex-col px-4 pt-36 pb-[var(--composer-height,7rem)]">
              {messages.length === 0 && pending.length === 0 && !typing && (
                <p className="py-16 text-center text-sm text-muted-foreground">
                  Say hello to {bot.name}.
                </p>
              )}
              {items.map((item, index) => {
                if (item.type === "activity") {
                  return (
                    <BotActivity key={item.key} messages={item.messages} bots={bots} self={bot} />
                  );
                }

                const { message } = item;
                const handoff = handoffs[message.id];
                const before = items[index - 1];
                const after = items[index + 1];
                const together = before?.type === "message" && before.message.role === message.role;
                const joined = {
                  above: together,
                  below: after?.type === "message" && after.message.role === message.role,
                };
                return (
                  <RiseIn
                    key={handoff?.key ?? item.key}
                    when={sending.has(message.id) || arrived.has(message.id)}
                    className={cn(index > 0 && (together ? "mt-1.5" : "mt-5"))}
                  >
                    <Message
                      align={isPersons(message) ? "end" : "start"}
                      aria-busy={sending.has(message.id) || undefined}
                    >
                      {isOpen(messages, message) && message.questions ? (
                        <BotAsks botName={bot.name} questions={message.questions} send={onSend} />
                      ) : (
                        <BotChatBubble
                          botId={bot.id}
                          bot={bot}
                          message={message}
                          bots={bots}
                          previews={handoff?.previews}
                          onQuote={(quoted) => setQuoting(quoteOf(quoted))}
                          onOpenArtifact={onOpenArtifact}
                          openArtifact={openArtifact}
                          joined={joined}
                        />
                      )}
                    </Message>
                  </RiseIn>
                );
              })}
              {typing && (
                <div className="mt-3 min-h-6">
                  <TypingIndicator bot={bot} activity={activity} />
                </div>
              )}
              {error && (
                <p
                  role="alert"
                  className="mt-4 rounded-lg border border-destructive/30 bg-destructive/10 px-3.5 py-2.5 text-xs text-destructive"
                >
                  {error}
                </p>
              )}
            </div>
          </GenerativeUiHostContext>
        </div>
        <div
          ref={composer}
          className="pointer-events-none absolute inset-x-0 bottom-0 bg-[linear-gradient(to_top,var(--background)_0%,color-mix(in_oklch,var(--background)_85%,transparent)_42%,color-mix(in_oklch,var(--background)_40%,transparent)_74%,transparent_100%)] pt-8"
        >
          <div className="pointer-events-auto mx-auto w-full max-w-4xl px-4 pb-3 md:pb-6">
            <BotComposer
              botId={bot.id}
              onSend={onSend}
              quoting={quoting}
              quoteAuthor={quoting ? quoteAuthor(quoting, bot, bots) : ""}
              onClearQuote={() => setQuoting(null)}
              placeholder={`Message ${bot.name}, @ to mention a bot or thread, / for a skill`}
            />
          </div>
        </div>
      </div>
    </div>
  );
}

function BotAsks({
  botName,
  questions,
  send,
}: {
  botName: string;
  questions: NonNullable<BotChatMessage["questions"]>;
  send: (text: string) => Promise<boolean>;
}) {
  const providerKey = questions[0]?.providerKey;

  if (providerKey) return <ProviderKeyForm botName={botName} ask={providerKey} onSaved={send} />;

  return <BotQuestionForm botName={botName} questions={questions} onSubmit={send} />;
}

function TypingIndicator({ bot, activity }: { bot: Bot; activity: string | null }) {
  return (
    <p
      role="status"
      aria-label={activity ?? `${bot.name} is typing`}
      className="indicator-in flex items-center gap-2.5 text-xs text-muted-foreground"
    >
      <BotAvatar bot={bot} mood="working" className="size-6" />
      <span className={cn(activity && "shimmer")}>{activity ?? `${bot.name} is typing…`}</span>
    </p>
  );
}
