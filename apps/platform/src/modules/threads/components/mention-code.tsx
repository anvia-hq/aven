import type { ComponentProps } from "react";

import { useOpenFile } from "../hooks/use-open-file";
import { MENTION_MARK } from "../mentions";
import { MentionChip } from "./mention-chip";
import { SentPersonMention } from "./person-chip";

export function mentionCode({
  node: _node,
  children,
  ...props
}: ComponentProps<"code"> & { node?: unknown }) {
  if (typeof children === "string" && children.startsWith(MENTION_MARK)) {
    const [type, ...name] = children.slice(MENTION_MARK.length).split(":");

    if (type === "person") return <SentPersonMention name={name.join(":")} />;

    return <SentMention type={type === "file" ? "file" : "skill"} name={name.join(":")} />;
  }

  return <code {...props}>{children}</code>;
}

function SentMention({ type, name }: { type: "file" | "skill"; name: string }) {
  const openFile = useOpenFile();

  return (
    <MentionChip type={type} name={name} onOpen={openFile ? () => openFile(name) : undefined} />
  );
}
