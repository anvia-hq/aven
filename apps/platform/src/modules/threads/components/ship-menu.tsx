import { IconChevronDown, IconPlus, IconSparkles } from "@tabler/icons-react";

import { Button } from "@aven/ui/button";
import { FLOATING_BUTTON } from "@/lib/floating-button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@aven/ui/dropdown-menu";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";

type Props = {
  disabled: boolean;
  custom: boolean;
  canOpenNew: boolean;
  onNew: () => void;
  onSetUp: () => void;
};

export function ShipMenu({ disabled, custom, canOpenNew, onNew, onSetUp }: Props) {
  return (
    <DropdownMenu>
      <Tooltip>
        <TooltipTrigger
          render={
            <DropdownMenuTrigger
              render={
                <Button
                  variant="outline"
                  size="icon-sm"
                  className={FLOATING_BUTTON}
                  aria-label="More ways to ship"
                />
              }
            />
          }
        >
          <IconChevronDown />
        </TooltipTrigger>
        <TooltipContent>More shipping options</TooltipContent>
      </Tooltip>
      <DropdownMenuContent align="end" className="min-w-48 whitespace-nowrap">
        {canOpenNew && (
          <DropdownMenuItem disabled={disabled} onClick={onNew}>
            <IconPlus /> Ship as a new PR
          </DropdownMenuItem>
        )}
        <DropdownMenuItem disabled={disabled} onClick={onSetUp}>
          <IconSparkles /> {custom ? "Change how Ship works" : "Set up shipping"}
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
