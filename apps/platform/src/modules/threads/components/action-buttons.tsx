import { IconPlayerPlay, IconStar, IconStarFilled } from "@tabler/icons-react";
import { useState } from "react";

import { Button } from "@aven/ui/button";
import { Popover, PopoverContent, PopoverTrigger } from "@aven/ui/popover";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";
import type { ThreadAction } from "@aven/protocol/types";
import { ActionTooltip } from "@/components/action-tooltip";
import { FLOATING_BUTTON } from "@/lib/floating-button";

import { useThreadActions } from "../hooks/use-thread-actions";
import type { Thread } from "../types";

export function ActionButtons({ thread }: { thread: Thread }) {
  const { actions, problem, starting, start, favorites, toggleFavorite } = useThreadActions(
    thread.id,
    thread.projectId,
    thread.running,
    thread.agentBackend,
  );
  const [open, setOpen] = useState(false);

  if (problem) {
    return (
      <Tooltip>
        <TooltipTrigger render={<span tabIndex={0} className="text-xs text-destructive" />}>
          .aven/actions.yml has a problem
        </TooltipTrigger>
        <TooltipContent>{problem}</TooltipContent>
      </Tooltip>
    );
  }

  if (actions.length === 0) return null;

  const disabled = (action: ThreadAction) =>
    starting !== null || (action.kind === "prompt" && thread.running);
  const pinned = actions.filter((action) => favorites.includes(action.name));

  return (
    <>
      {pinned.map((action) => (
        <Button
          key={action.name}
          variant="outline"
          size="sm"
          className={FLOATING_BUTTON}
          disabled={disabled(action)}
          onClick={() => void start(action)}
        >
          <IconPlayerPlay />
          {starting === action.name ? `${action.name}…` : action.name}
        </Button>
      ))}
      <Popover open={open} onOpenChange={setOpen}>
        <Tooltip>
          <TooltipTrigger
            render={
              <PopoverTrigger
                render={
                  <Button
                    variant="outline"
                    size="sm"
                    className={FLOATING_BUTTON}
                    aria-label="Actions"
                  />
                }
              />
            }
          >
            <IconPlayerPlay />
          </TooltipTrigger>
          <TooltipContent>Project actions (.aven/actions.yml)</TooltipContent>
        </Tooltip>
        <PopoverContent align="end" side="top" className="w-64 gap-0.5 p-1.5">
          {actions.map((action) => {
            const favorite = favorites.includes(action.name);
            return (
              <div
                key={action.name}
                className="flex items-center gap-1 rounded-md transition-colors hover:bg-foreground/15"
              >
                <Button
                  variant="ghost"
                  size="sm"
                  className="min-w-0 flex-1 justify-start hover:bg-transparent dark:hover:bg-transparent"
                  disabled={disabled(action)}
                  onClick={() => {
                    setOpen(false);
                    void start(action);
                  }}
                >
                  <IconPlayerPlay />
                  <span className="truncate">{action.name}</span>
                </Button>
                <ActionTooltip label={favorite ? "Unpin from bar" : "Pin to action bar"}>
                  <Button
                    variant="ghost"
                    size="icon-sm"
                    className="hover:bg-transparent dark:hover:bg-transparent"
                    aria-pressed={favorite}
                    aria-label={
                      favorite
                        ? `Remove ${action.name} from the buttons`
                        : `Show ${action.name} as a button`
                    }
                    onClick={() => toggleFavorite(action.name)}
                  >
                    {favorite ? <IconStarFilled className="text-primary" /> : <IconStar />}
                  </Button>
                </ActionTooltip>
              </div>
            );
          })}
        </PopoverContent>
      </Popover>
    </>
  );
}
