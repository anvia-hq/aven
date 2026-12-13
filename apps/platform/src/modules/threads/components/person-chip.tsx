import { IconSparkles } from "@tabler/icons-react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Avatar, AvatarFallback, AvatarImage } from "@aven/ui/avatar";
import { initials } from "@/lib/format";

import type { MentionPerson } from "../types";

export function PersonAvatar({ name, image }: Pick<MentionPerson, "name" | "image">) {
  return (
    <Avatar size="sm" className="size-5">
      {image && <AvatarImage src={image} alt="" />}
      <AvatarFallback>{initials(name)}</AvatarFallback>
    </Avatar>
  );
}

export function PersonChip({ name, image }: Pick<MentionPerson, "name" | "image">) {
  return (
    <ActionTooltip label={`Mentions ${name}`}>
      <span
        className="inline-flex h-fit items-center gap-1 rounded bg-code/10 px-1 py-0.5 align-middle font-mono text-[0.85em] leading-none font-medium text-code"
        data-mention="person"
      >
        <PersonAvatar name={name} image={image} />
        {name}
      </span>
    </ActionTooltip>
  );
}

export function SentPersonMention({ name }: { name: string }) {
  return (
    <ActionTooltip label={`Mentions ${name}`}>
      <span
        className="inline-flex h-fit items-center gap-1 rounded bg-code/10 px-1 py-0.5 align-middle font-mono text-[0.85em] leading-none font-medium text-code"
        data-mention="person"
      >
        @{name}
      </span>
    </ActionTooltip>
  );
}

export function AgentChip() {
  return (
    <ActionTooltip label="Asks the agent">
      <span
        className="inline-flex h-fit items-center gap-1 rounded bg-primary/10 px-1 py-0.5 align-middle text-[0.85em] leading-none font-medium text-primary"
        data-mention="agent"
      >
        <IconSparkles className="size-3.5" />
        agent
      </span>
    </ActionTooltip>
  );
}
