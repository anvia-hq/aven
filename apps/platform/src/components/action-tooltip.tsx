import type { ReactElement, ReactNode } from "react";

import { Kbd } from "@aven/ui/kbd";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";

type Props = {
  label: ReactNode;
  shortcut?: string;
  side?: "top" | "bottom" | "left" | "right";
  sideOffset?: number;
  align?: "start" | "center" | "end";
  className?: string;
  children: ReactElement;
};

export function ActionTooltip({
  label,
  shortcut,
  side = "top",
  sideOffset = 6,
  align = "center",
  className,
  children,
}: Props) {
  if (!label) return children;

  return (
    <Tooltip>
      <TooltipTrigger render={children} />
      <TooltipContent side={side} sideOffset={sideOffset} align={align} className={className}>
        <span>{label}</span>
        {shortcut && <Kbd>{shortcut}</Kbd>}
      </TooltipContent>
    </Tooltip>
  );
}
