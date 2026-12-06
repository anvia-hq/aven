import { IconArrowUp } from "@tabler/icons-react";
import type { CSSProperties } from "react";

import { Button } from "@aven/ui/button";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";

type Props = { suggestions: string[]; onPick: (text: string) => void };

export function FollowUpChips({ suggestions, onPick }: Props) {
  if (suggestions.length === 0) return null;

  return (
    <ul
      aria-label="Suggested replies"
      data-slot="follow-ups"
      className="flex shrink-0 items-center gap-2"
    >
      {suggestions.map((text, index) => (
        <li
          key={text}
          style={{ transitionDelay: `${index * 40}ms` } as CSSProperties}
          className="max-w-[16rem] min-w-0 shrink-0 transition-[opacity] duration-200 ease-out starting:opacity-0 motion-reduce:transition-none"
        >
          <Tooltip>
            <TooltipTrigger
              render={
                <Button
                  variant="outline"
                  size="sm"
                  className="max-w-full gap-1.5 rounded-full bg-card pr-2.5 pl-1.5 hover:bg-muted dark:bg-card dark:hover:bg-muted"
                  onClick={() => onPick(text)}
                />
              }
            >
              <span className="flex size-4 shrink-0 items-center justify-center rounded-full bg-foreground text-background">
                <IconArrowUp className="size-3" />
              </span>
              <span className="truncate">{text}</span>
            </TooltipTrigger>
            <TooltipContent side="top" className="max-w-sm">
              {text}
            </TooltipContent>
          </Tooltip>
        </li>
      ))}
    </ul>
  );
}
