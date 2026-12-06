import { IconFile, IconX } from "@tabler/icons-react";

import { Button } from "@aven/ui/button";
import { fileSize } from "@/lib/format";

export function FileChip({
  name,
  size,
  onRemove,
}: {
  name: string;
  size: number;
  onRemove?: () => void;
}) {
  return (
    <div className="flex h-14 max-w-56 items-center gap-2 rounded-2xl border bg-card px-3 text-xs">
      <IconFile className="size-4 shrink-0 text-muted-foreground" />
      <div className="flex min-w-0 flex-col">
        <span className="truncate font-medium" title={name}>
          {name}
        </span>
        <span className="text-muted-foreground">{fileSize(size)}</span>
      </div>
      {onRemove && (
        <Button
          variant="ghost"
          size="icon-xs"
          className="rounded-full"
          aria-label={`Remove ${name}`}
          onClick={onRemove}
        >
          <IconX />
        </Button>
      )}
    </div>
  );
}
