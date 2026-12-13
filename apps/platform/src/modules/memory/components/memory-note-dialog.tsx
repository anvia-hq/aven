import { MEMORY_NOTE_MAX } from "@aven/protocol/memory";
import { useState, type FormEvent } from "react";

import { Button } from "@aven/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@aven/ui/dialog";
import { Field, FieldDescription, FieldLabel } from "@aven/ui/field";
import { Form } from "@aven/ui/form";
import { Textarea } from "@aven/ui/textarea";
import { TextField } from "@aven/ui/text-field";

import { useMemory } from "../hooks/use-memory";
import type { MemoryNote } from "../types";

const NAME_PATTERN = "[a-z0-9][a-z0-9._\\-]{0,78}\\.md";

function EditNoteForm({ note, onDone }: { note: MemoryNote; onDone: () => void }) {
  const { update } = useMemory();
  const [busy, setBusy] = useState(false);

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const form = new FormData(event.currentTarget);
    const input = { name: String(form.get("name")).trim(), body: String(form.get("body")) };
    setBusy(true);
    try {
      const saved = await update(note, input);

      if (saved) onDone();
    } finally {
      setBusy(false);
    }
  }

  return (
    <Form onSubmit={handleSubmit} className="flex flex-col gap-4">
      <DialogHeader>
        <DialogTitle>Edit {note.name}</DialogTitle>
        <DialogDescription>
          One fact your agents should know in later conversations. Start it with a description line,
          as your agents do, so they can tell when it matters.
        </DialogDescription>
      </DialogHeader>
      <TextField
        label="Name"
        name="name"
        required
        defaultValue={note.name}
        placeholder="prefers-small-commits.md"
        pattern={NAME_PATTERN}
        title="Lowercase letters, digits, '.', '_' and '-', ending in .md"
      />
      <Field>
        <FieldLabel>Note</FieldLabel>
        <Textarea
          name="body"
          aria-label="Note"
          required
          maxLength={MEMORY_NOTE_MAX}
          defaultValue={note.body}
          className="max-h-96 min-h-40 font-mono text-xs"
        />
        <FieldDescription>
          Type is user, feedback, project or reference. Never put a secret in a note.
        </FieldDescription>
      </Field>
      <DialogFooter>
        <Button type="submit" disabled={busy}>
          Save changes
        </Button>
      </DialogFooter>
    </Form>
  );
}

export function EditNoteDialog({
  note,
  open,
  onOpenChange,
}: {
  note: MemoryNote;
  open: boolean;
  onOpenChange: (open: boolean) => void;
}) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-lg">
        <EditNoteForm note={note} onDone={() => onOpenChange(false)} />
      </DialogContent>
    </Dialog>
  );
}
