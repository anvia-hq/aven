import { IconCodeblock, IconFolder } from "@tabler/icons-react";
import { cn } from "cn";

import { Button } from "@aven/ui/button";
import type { Mentionable } from "../types";
import { bubbleInk } from "@/lib/bubble-tint";
import { FileIcon } from "@/modules/files/components/file-icon";

function mentionTitle(type: Mentionable["type"], name: string) {
  if (type !== "file") return `Skill ${name}`;

  return name.endsWith("/") ? `Folder ${name}` : `File ${name}`;
}

export function MentionChip({
  type,
  name,
  color,
  onOpen,
}: Mentionable & { color?: string; onOpen?: () => void }) {
  const className = cn(
    "font-mono text-[0.85em] font-medium whitespace-nowrap",
    color ? bubbleInk(color) : "text-code",
  );
  const content = (
    <>
      {type === "file" &&
        (name.endsWith("/") ? (
          <IconFolder className="mr-1 inline-block size-3.5 align-[-0.2em]" />
        ) : (
          <FileIcon path={name} className="my-0! mr-1 inline-block size-3.5 align-[-0.2em]" />
        ))}
      <span className="underline decoration-current/50 underline-offset-[3px]">{name}</span>
    </>
  );

  if (onOpen && type === "file" && !name.endsWith("/")) {
    return (
      <Button
        variant="link"
        className={cn(
          "inline h-auto cursor-pointer rounded-sm border-0 p-0 align-baseline select-text hover:no-underline focus-visible:ring-2 active:not-aria-[haspopup]:translate-y-0 hover:[&>span]:decoration-current",
          className,
        )}
        title={`Open ${name} in Files`}
        data-mention={type}
        onClick={onOpen}
      >
        {content}
      </Button>
    );
  }

  return (
    <span className={className} title={mentionTitle(type, name)} data-mention={type}>
      {content}
    </span>
  );
}

export function CommandChip({ name }: { name: string }) {
  return (
    <span
      className="font-mono text-[0.85em] font-medium whitespace-nowrap text-code"
      title={`Command /${name}`}
      data-mention="command"
    >
      <IconCodeblock className="mr-1 inline-block size-3.5 align-[-0.2em]" />
      <span className="underline decoration-current/50 underline-offset-[3px]">/{name}</span>
    </span>
  );
}
