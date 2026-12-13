import { IconCheck, IconLoader2, IconPlus } from "@tabler/icons-react";
import { useEffect, useState, type FormEvent } from "react";

import { Button } from "@aven/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@aven/ui/dialog";
import { Form } from "@aven/ui/form";
import { TextField } from "@aven/ui/text-field";

import { RuntimeCommand } from "./runtime-command";
import { useRuntimes } from "../hooks/use-runtimes";
import type { CreatedRuntime } from "../types";

const CONNECT_POLL_MS = 2_500;

function Started({ created, onDone }: { created: CreatedRuntime; onDone: () => void }) {
  const [dirs, setDirs] = useState("");
  const { runtimes, refresh } = useRuntimes();
  const live = runtimes.find((runtime) => runtime.id === created.runtime.id);
  const online = live?.online === true;

  useEffect(() => {
    if (online) return;

    let cancelled = false;
    let timer: ReturnType<typeof setTimeout> | undefined;

    async function poll() {
      await refresh();

      if (!cancelled) timer = setTimeout(() => void poll(), CONNECT_POLL_MS);
    }

    timer = setTimeout(() => void poll(), CONNECT_POLL_MS);
    return () => {
      cancelled = true;

      if (timer) clearTimeout(timer);
    };
  }, [online, refresh]);

  return (
    <div className="flex flex-col gap-4">
      <DialogHeader>
        <DialogTitle>Start {created.runtime.name}</DialogTitle>
        <DialogDescription>
          Run this on the machine you want to use (macOS or Linux). It installs what is missing and
          keeps the runner running as a service. The token is shown once; if you lose it, rotate the
          token or revoke the runtime.
        </DialogDescription>
      </DialogHeader>
      <div className="flex flex-col gap-1.5">
        <TextField
          label="Folders to serve (optional)"
          placeholder="/path/to/code"
          value={dirs}
          onChange={(event) => setDirs(event.target.value)}
        />
        <p className="text-xs text-muted-foreground">
          Leave empty to serve the user&apos;s home folder. Separate multiple absolute paths with{" "}
          <code className="font-mono text-foreground">:</code>.
        </p>
      </div>
      <RuntimeCommand token={created.token} dirs={dirs} />
      <div
        role="status"
        className="flex items-center gap-2 rounded-md border border-border bg-muted/30 px-3 py-2 text-xs text-muted-foreground"
      >
        {online ? (
          <>
            <IconCheck aria-hidden className="size-3.5 shrink-0 text-success" />
            <span className="font-medium text-foreground">
              {created.runtime.name} is connected and ready.
            </span>
          </>
        ) : (
          <>
            <IconLoader2 aria-hidden className="size-3.5 shrink-0 animate-spin" />
            <span>Waiting for {created.runtime.name} to connect…</span>
          </>
        )}
      </div>
      <DialogFooter>
        <Button type="button" onClick={onDone}>
          Done
        </Button>
      </DialogFooter>
    </div>
  );
}

export function NewRuntimeDialog() {
  const [open, setOpen] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [name, setName] = useState("");
  const [created, setCreated] = useState<CreatedRuntime | null>(null);
  const { create } = useRuntimes();

  function handleOpenChange(next: boolean) {
    setOpen(next);

    if (!next) {
      setName("");
      setCreated(null);
    }
  }

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setSubmitting(true);
    setCreated(await create({ name: name.trim() }));
    setSubmitting(false);
  }

  return (
    <Dialog open={open} onOpenChange={handleOpenChange}>
      <DialogTrigger render={<Button />}>
        <IconPlus /> Add runtime
      </DialogTrigger>
      <DialogContent className="sm:max-w-lg">
        {created ? (
          <Started created={created} onDone={() => handleOpenChange(false)} />
        ) : (
          <Form onSubmit={handleSubmit} className="flex flex-col gap-4">
            <DialogHeader>
              <DialogTitle>Add runtime</DialogTitle>
              <DialogDescription>
                A runtime is a machine that runs agents for your threads. Once connected, only you
                can run threads on it (workspace owners and admins can still manage it), and
                commands run directly on that machine as the user who starts it.
              </DialogDescription>
            </DialogHeader>
            <TextField
              label="Name"
              required
              placeholder="my-laptop"
              value={name}
              onChange={(event) => setName(event.target.value)}
            />
            <DialogFooter>
              <Button type="submit" disabled={submitting || !name.trim()}>
                Add runtime
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}
