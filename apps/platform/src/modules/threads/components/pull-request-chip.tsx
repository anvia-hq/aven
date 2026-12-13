import { IconExternalLink } from "@tabler/icons-react";

import { Button } from "@aven/ui/button";
import { FLOATING_BUTTON } from "@/lib/floating-button";
import { ButtonGroup } from "@aven/ui/button-group";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuGroup,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuTrigger,
} from "@aven/ui/dropdown-menu";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";
import { ActionTooltip } from "@/components/action-tooltip";

import type { ThreadPullRequest } from "../types";

type Props = { pullRequests: ThreadPullRequest[] };

export function PullRequestChip({ pullRequests }: Props) {
  const [newest] = pullRequests;

  if (!newest) return null;

  const more = pullRequests.length - 1;
  return (
    <ButtonGroup className="[&>[data-slot]:first-child]:rounded-l-full! [&>[data-slot]:not(:has(~[data-slot]))]:rounded-r-full!">
      <ActionTooltip label={`${newest.title} (${newest.state})`} className="max-w-72">
        <Button
          variant="outline"
          size="sm"
          className={FLOATING_BUTTON}
          nativeButton={false}
          role="link"
          render={<a href={newest.url} target="_blank" rel="noreferrer" />}
        >
          #{newest.number}
          <IconExternalLink />
        </Button>
      </ActionTooltip>
      {more > 0 && (
        <DropdownMenu>
          <Tooltip>
            <TooltipTrigger
              render={
                <DropdownMenuTrigger
                  render={
                    <Button
                      variant="outline"
                      size="sm"
                      aria-label={`All ${pullRequests.length} pull requests for this thread`}
                      className={FLOATING_BUTTON}
                    />
                  }
                />
              }
            >
              +{more}
            </TooltipTrigger>
            <TooltipContent>All pull requests for this thread</TooltipContent>
          </Tooltip>
          <DropdownMenuContent align="start" className="w-72">
            <DropdownMenuGroup>
              <DropdownMenuLabel>Pull requests</DropdownMenuLabel>
              {pullRequests.map((pull) => (
                <DropdownMenuItem
                  key={pull.number}
                  render={<a href={pull.url} target="_blank" rel="noreferrer" />}
                >
                  <span className="shrink-0 text-muted-foreground">#{pull.number}</span>
                  <span className="min-w-0 flex-1 truncate">{pull.title}</span>
                  <span className="shrink-0 text-xs text-muted-foreground">{pull.state}</span>
                </DropdownMenuItem>
              ))}
            </DropdownMenuGroup>
          </DropdownMenuContent>
        </DropdownMenu>
      )}
    </ButtonGroup>
  );
}
