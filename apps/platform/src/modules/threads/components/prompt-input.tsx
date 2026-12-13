import {
  ChatProvider,
  ComposerPrimitive,
  useComposer,
  type ComposerInputEntity,
  type ComposerTriggerItem,
} from "@anvia/react/chat";
import { IconArrowUp, IconPlayerStopFilled, IconSparkles } from "@tabler/icons-react";
import { cn } from "cn";
import { useEffect, useRef, type KeyboardEvent, type MouseEvent, type ReactNode } from "react";

import { ActionTooltip } from "@/components/action-tooltip";
import { useMediaQuery } from "@aven/ui/use-media-query";
import { Button } from "@aven/ui/button";

import { useAttachmentDrop } from "../hooks/use-attachment-drop";
import { useAttachments } from "../hooks/use-attachments";
import { useComposerDraft } from "../hooks/use-composer-draft";
import { useComposerChat } from "../hooks/use-composer-chat";
import { useMentionPeople } from "../hooks/use-mention-people";
import { useMentions } from "../hooks/use-mentions";
import { useModelSelection } from "../hooks/use-model-selection";
import { useSendComposer } from "../hooks/use-send-composer";
import { AGENT_ENTITY, COMPACT_COMMAND, mentionOf, personIdOf } from "../mentions";
import type { AgentBackendKind } from "@aven/protocol/types";

import type { MentionPerson, OutgoingMessage, RunSelection } from "../types";
import { AttachButton } from "./attach-button";
import { CommandChip, MentionChip } from "./mention-chip";
import { MentionMenu } from "./mention-menu";
import { AgentChip, PersonAvatar, PersonChip } from "./person-chip";
import { ModelMenu } from "./model-menu";
import { PendingAttachments } from "./pending-attachments";

type Props = {
  onSubmit: (message: OutgoingMessage, selection: RunSelection) => boolean | Promise<boolean>;
  placeholder?: string;
  running?: boolean;
  onStop?: () => void;
  onCompact?: (selection: RunSelection) => boolean | Promise<boolean>;
  autoFocus?: boolean;
  threadId?: string;
  draftId?: string;
  tools?: ReactNode;
  backend?: AgentBackendKind;
};

const swap =
  "absolute transition-[opacity,scale] duration-200 ease-out motion-reduce:transition-none";

const renderEntity =
  (people: MentionPerson[]) =>
  ({ triggerId, id, text }: ComposerInputEntity) => {
    if (id === COMPACT_COMMAND) return <CommandChip name="compact" />;

    if (id === AGENT_ENTITY) return <AgentChip />;

    const personId = personIdOf(id);

    if (personId !== undefined) {
      const person = people.find((each) => each.id === personId);
      const name = person?.name ?? /^@\[(.*)\]\(/.exec(text)?.[1] ?? "Teammate";
      return <PersonChip name={name} image={person?.image ?? null} />;
    }

    const mention = mentionOf(triggerId, id);
    return mention ? <MentionChip {...mention} /> : null;
  };

function personIcon(people: MentionPerson[], item: ComposerTriggerItem) {
  if (item.id === AGENT_ENTITY) return <IconSparkles className="size-5 p-0.5" />;

  const id = personIdOf(item.id);

  if (id === undefined) return null;

  const person = people.find((each) => each.id === id);
  return person ? <PersonAvatar name={person.name} image={person.image} /> : null;
}

export function PromptInput({ threadId, draftId, ...props }: Props) {
  const chat = useComposerChat();
  const people = useMentionPeople(threadId);
  const triggers = useMentions(threadId, people);
  const draftKey = draftId ?? threadId;
  return (
    <ChatProvider controller={chat}>
      <ComposerPrimitive.Root
        key={draftKey}
        triggers={triggers}
        className="contents"
        onSubmit={(event) => event.preventDefault()}
      >
        <Composer threadId={threadId} draftId={draftId} people={people} {...props} />
      </ComposerPrimitive.Root>
    </ChatProvider>
  );
}

function Composer({
  onSubmit,
  placeholder = "Ask anything about the codebase…",
  running = false,
  onStop,
  onCompact,
  autoFocus,
  threadId,
  draftId,
  tools,
  backend,
  people,
}: Props & { people: MentionPerson[] }) {
  const composer = useComposer();
  const wide = useMediaQuery("(min-width: 768px)");
  const editor = useRef<HTMLDivElement>(null);
  const model = useModelSelection(threadId, backend);
  const draftKey = draftId ?? threadId;
  const attachments = useAttachments(draftKey);
  useComposerDraft(draftKey, composer, attachments);
  const drop = useAttachmentDrop(attachments);
  const selection = model.selection;

  const { canSend, submit } = useSendComposer({
    composer,
    attachments,
    selection,
    running,
    onSubmit,
    onCompact,
  });

  useEffect(() => {
    if (autoFocus) editor.current?.querySelector<HTMLElement>("[contenteditable]")?.focus();
  }, [autoFocus]);

  function handleKeyDown(event: KeyboardEvent<HTMLDivElement>) {
    if (event.key !== "Enter" || event.shiftKey || event.nativeEvent.isComposing) return;

    if (composer.activeTrigger?.items.length) return;

    event.preventDefault();
    event.stopPropagation();
    void submit();
  }

  function focusOnBoxClick(event: MouseEvent<HTMLDivElement>) {
    const target = event.target as HTMLElement;

    if (target.closest("button, a, input, [contenteditable], [role='menu'], [role='listbox']"))
      return;

    editor.current?.querySelector<HTMLElement>("[contenteditable]")?.focus();
  }

  const box = (
    <div
      className="relative flex cursor-text flex-col rounded-2xl border border-foreground/15 bg-(--chrome) px-4 pt-4 pb-0 ring-3 ring-transparent transition-[border-color,box-shadow,background-color] duration-200 ease-out focus-within:border-ring focus-within:ring-ring/15 data-[dragging]:border-ring data-[dragging]:bg-accent/40 motion-reduce:transition-none"
      {...drop}
      onKeyDownCapture={handleKeyDown}
      onClick={focusOnBoxClick}
    >
      <PendingAttachments files={attachments.files} onRemove={attachments.remove} className="p-1" />
      <MentionMenu icon={(item) => personIcon(people, item)} />
      <ComposerPrimitive.Input
        ref={editor}
        aria-label="Prompt"
        placeholder={placeholder}
        renderEntity={renderEntity(people)}
        className="max-h-60 min-h-14 overflow-y-auto p-1 text-[max(1rem,16px)] leading-6 md:text-sm [&_.ProseMirror]:min-h-12 [&_.ProseMirror]:cursor-text"
      />
      <div className="flex items-center justify-between gap-2 pt-2 pb-4">
        <AttachButton
          onPick={attachments.add}
          title="Attach files: images are shown to the model, every file is copied into the sandbox"
        />
        {wide && tools}
        <div className="flex min-w-0 flex-1 items-center justify-end gap-2">
          <ModelMenu model={model} />
          <ActionTooltip
            label={running ? "Stop agent" : "Send"}
            shortcut={running ? undefined : "↵"}
          >
            <span className="inline-flex">
              <Button
                size="icon-sm"
                className="relative size-9 rounded-full md:size-7"
                aria-label={running ? "Stop" : "Send"}
                disabled={!running && !canSend}
                onClick={running ? onStop : () => void submit()}
              >
                <IconArrowUp className={cn(swap, running && "scale-50 opacity-0")} />
                <IconPlayerStopFilled className={cn(swap, !running && "scale-50 opacity-0")} />
              </Button>
            </span>
          </ActionTooltip>
        </div>
      </div>
    </div>
  );

  if (!wide && tools) {
    return (
      <div className="flex flex-col gap-2.5">
        <div className="flex flex-wrap items-center justify-center gap-2">{tools}</div>
        {box}
      </div>
    );
  }

  return box;
}
