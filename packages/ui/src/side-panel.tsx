import { IconX } from "@tabler/icons-react";
import type { ComponentType, ReactNode } from "react";

import { Button } from "./button";
import { Tooltip, TooltipContent, TooltipTrigger } from "./tooltip";

type Props = {
  title: string;
  icon: ComponentType<{ className?: string }>;
  actions?: ReactNode;
  onClose: () => void;
  children: ReactNode;
};

export function SidePanel({ title, icon: Icon, actions, onClose, children }: Props) {
  return (
    <section
      className="flex size-full min-w-0 flex-col overflow-hidden bg-background"
      aria-label={title}
    >
      <header className="flex h-11 shrink-0 items-center gap-2 border-b px-4">
        <Icon className="size-4 text-muted-foreground" />
        <h2 className="text-sm font-medium">{title}</h2>
        {actions ?? <span className="flex-1" />}
        <Tooltip>
          <TooltipTrigger
            render={
              <Button
                variant="ghost"
                size="icon-sm"
                aria-label={`Close ${title.toLowerCase()}`}
                onClick={onClose}
              />
            }
          >
            <IconX />
          </TooltipTrigger>
          <TooltipContent>Close</TooltipContent>
        </Tooltip>
      </header>
      {children}
    </section>
  );
}
