import { IconStar } from "@tabler/icons-react";
import { Link, useRouterState } from "@tanstack/react-router";

import { ActionTooltip } from "@/components/action-tooltip";
import { AvatarBadge } from "@aven/ui/avatar";
import { SidebarMenu, SidebarMenuButton, SidebarMenuItem } from "@aven/ui/sidebar";

import { ATTENTION_LABEL } from "../attention";
import { useBotLastMessages } from "../hooks/use-bot-last-messages";
import { useBots } from "../hooks/use-bots";
import { useBotsWorking } from "../hooks/use-bots-working";
import { BotAvatar } from "./bot-avatar";

export function BotSidebar() {
  const { bots, main, loaded } = useBots();
  const lastMessages = useBotLastMessages();
  const working = useBotsWorking();
  const pathname = useRouterState({ select: (state) => state.location.pathname });
  const others = bots.filter((bot) => !bot.isMain);

  return (
    <>
      {!loaded && (
        <div className="mx-auto mt-2 mb-3 h-[130px] w-32 rounded-xl bg-sidebar-accent/50 group-data-[collapsible=icon]:hidden" />
      )}
      {main && (
        <div className="mx-auto mt-2 mb-3">
          <Link
            to="/bot"
            aria-label={`${main.name}, main bot`}
            className="flex w-32 flex-col items-center gap-1.5 rounded-xl px-3 py-3 text-xs text-sidebar-foreground transition-colors outline-none hover:bg-sidebar-accent focus-visible:ring-2 focus-visible:ring-sidebar-ring data-[active=true]:bg-sidebar-accent group-data-[collapsible=icon]:w-auto group-data-[collapsible=icon]:p-1"
            data-active={pathname === "/bot" || pathname === "/bot/"}
          >
            <BotAvatar
              bot={main}
              mood={working.has(main.id) ? "working" : "idle"}
              steady
              className="size-20 text-4xl group-data-[collapsible=icon]:size-8 group-data-[collapsible=icon]:text-sm"
            >
              <ActionTooltip label="Main bot — receives webhooks and default tasks" side="right">
                <AvatarBadge className="size-5! [&>svg]:size-3!">
                  <IconStar />
                </AvatarBadge>
              </ActionTooltip>
              {main.attention && (
                <ActionTooltip label={ATTENTION_LABEL[main.attention.reason]} side="right">
                  <AvatarBadge
                    role="img"
                    aria-label={ATTENTION_LABEL[main.attention.reason]}
                    className="top-0 right-0 bottom-auto size-2.5! ring-sidebar"
                  />
                </ActionTooltip>
              )}
            </BotAvatar>
            <span className="max-w-full truncate group-data-[collapsible=icon]:hidden">
              {main.name}
            </span>
          </Link>
        </div>
      )}
      <SidebarMenu className="gap-2 px-2">
        {others.map((bot) => (
          <SidebarMenuItem key={bot.id}>
            <SidebarMenuButton
              render={<Link to="/bot/$botId" params={{ botId: bot.id }} />}
              isActive={pathname === `/bot/${bot.id}`}
              size="lg"
              tooltip={bot.name}
              className="gap-3 overflow-visible"
            >
              <BotAvatar
                bot={bot}
                mood={working.has(bot.id) ? "working" : "idle"}
                className="size-10 group-data-[collapsible=icon]:size-8"
              >
                {bot.attention && (
                  <ActionTooltip label={ATTENTION_LABEL[bot.attention.reason]} side="right">
                    <AvatarBadge
                      role="img"
                      aria-label={ATTENTION_LABEL[bot.attention.reason]}
                      className="size-2.5! ring-sidebar"
                    />
                  </ActionTooltip>
                )}
              </BotAvatar>
              <div className="flex min-w-0 flex-1 flex-col gap-0.5 group-data-[collapsible=icon]:hidden">
                <span className="truncate text-sm font-medium">{bot.name}</span>
                <span className="truncate text-xs text-muted-foreground">
                  {lastMessages[bot.id] || bot.description || "No messages yet"}
                </span>
              </div>
            </SidebarMenuButton>
          </SidebarMenuItem>
        ))}
      </SidebarMenu>
    </>
  );
}
