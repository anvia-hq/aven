import { BOT_COMPACT_TOKENS } from "@aven/protocol/bots";

import { Input } from "@aven/ui/input";
import { SettingsRow } from "@aven/ui/settings-section";
import { isSubscription } from "@/modules/providers/types";

import { useBotCompaction } from "../hooks/use-bot-compaction";
import { useBotModel } from "../hooks/use-bot-model";
import type { Bot } from "../types";

export function BotCompactionRow({ bot }: { bot: Bot }) {
  const { provider } = useBotModel(bot);
  const { text, setText, commit } = useBotCompaction(bot);

  if (provider && isSubscription(provider)) {
    return (
      <SettingsRow
        title="Auto-compaction"
        description={`${provider.name} manages its own session history.`}
      />
    );
  }

  return (
    <SettingsRow
      title="Auto-compaction"
      description="Summarize older turns past this token count (empty: 70% of context)."
    >
      <Input
        type="number"
        inputMode="numeric"
        aria-label={`Summarize the chat of ${bot.name} after this many tokens`}
        className="w-36"
        min={BOT_COMPACT_TOKENS.min}
        max={BOT_COMPACT_TOKENS.max}
        step={1000}
        placeholder="Automatic"
        value={text}
        onChange={(event) => setText(event.target.value)}
        onBlur={() => void commit()}
        onKeyDown={(event) => {
          if (event.key === "Enter") event.currentTarget.blur();
        }}
      />
    </SettingsRow>
  );
}
