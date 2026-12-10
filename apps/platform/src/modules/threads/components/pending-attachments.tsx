import { IconX } from "@tabler/icons-react";
import { cn } from "cn";

import { Button } from "@aven/ui/button";

import { FileChip } from "./file-chip";
import type { PendingFile } from "../types";

export function PendingAttachments({
  files,
  onRemove,
  className,
}: {
  files: PendingFile[];
  onRemove: (id: string) => void;
  className?: string;
}) {
  if (files.length === 0) return null;

  return (
    <div className={cn("flex flex-wrap gap-2 px-2 pt-2", className)}>
      {files.map(({ id, file, preview }) =>
        preview ? (
          <div key={id} className="relative size-14">
            <img
              src={preview}
              alt={file.name}
              className="size-14 rounded-2xl border object-cover"
            />
            <Button
              variant="secondary"
              size="icon-xs"
              aria-label={`Remove ${file.name}`}
              className="absolute -top-1.5 -right-1.5 rounded-full"
              onClick={() => onRemove(id)}
            >
              <IconX />
            </Button>
          </div>
        ) : (
          <FileChip key={id} name={file.name} size={file.size} onRemove={() => onRemove(id)} />
        ),
      )}
    </div>
  );
}
