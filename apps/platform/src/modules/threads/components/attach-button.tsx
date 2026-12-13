import { IconPaperclip } from "@tabler/icons-react";
import { useRef } from "react";

import { Button } from "@aven/ui/button";
import { Input } from "@aven/ui/input";
import { ActionTooltip } from "@/components/action-tooltip";

export function AttachButton({
  onPick,
  title,
  disabled = false,
}: {
  onPick: (files: FileList) => void;
  title: string;
  disabled?: boolean;
}) {
  const picker = useRef<HTMLInputElement>(null);
  return (
    <>
      <Input
        ref={picker}
        type="file"
        multiple
        hidden
        onChange={(event) => {
          if (event.target.files) onPick(event.target.files);

          event.target.value = "";
        }}
      />
      <ActionTooltip label={title} className="max-w-64">
        <span className="inline-flex">
          <Button
            variant="outline"
            size="icon-sm"
            className="size-9 rounded-full border-transparent bg-muted/40 text-muted-foreground md:size-7 dark:border-transparent dark:bg-muted/40"
            aria-label="Attach files"
            disabled={disabled}
            onClick={() => picker.current?.click()}
          >
            <IconPaperclip />
          </Button>
        </span>
      </ActionTooltip>
    </>
  );
}
