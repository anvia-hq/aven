import { IconTrash } from "@tabler/icons-react";
import { useEffect, useRef, useState } from "react";

import type { GitActionPayload } from "@aven/protocol/types";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@aven/ui/alert-dialog";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { Checkbox } from "@aven/ui/checkbox";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@aven/ui/dialog";
import { Input } from "@aven/ui/input";
import { Label } from "@aven/ui/label";
import { Textarea } from "@aven/ui/textarea";

import type { GitConfirmRequest, GitHygieneSummary } from "../types";

export function CreatePrDialog({
  open,
  defaultHead,
  defaultBase,
  onOpenChange,
  onSubmit,
}: {
  open: boolean;
  defaultHead: string;
  defaultBase: string;
  onOpenChange: (open: boolean) => void;
  onSubmit: (input: {
    title: string;
    body: string;
    head: string;
    base: string;
    draft: boolean;
  }) => void;
}) {
  const [title, setTitle] = useState("");
  const [body, setBody] = useState("");
  const [head, setHead] = useState(defaultHead);
  const [base, setBase] = useState(defaultBase);
  const [draft, setDraft] = useState(false);

  useEffect(() => {
    if (open) {
      setTitle("");
      setBody("");
      setHead(defaultHead);
      setBase(defaultBase);
      setDraft(false);
    }
  }, [defaultBase, defaultHead, open]);

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-lg">
        <DialogHeader>
          <DialogTitle>Create Pull Request</DialogTitle>
          <DialogDescription>
            Open a new GitHub pull request directly from Git Center.
          </DialogDescription>
        </DialogHeader>
        <div className="flex flex-col gap-2.5">
          <div className="grid grid-cols-2 gap-2">
            <Input
              value={head}
              onChange={(e) => setHead(e.target.value)}
              placeholder="Head branch"
            />
            <Input
              value={base}
              onChange={(e) => setBase(e.target.value)}
              placeholder="Base branch"
            />
          </div>
          <Input
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="Pull request title"
            className="text-xs"
          />
          <Textarea
            value={body}
            onChange={(e) => setBody(e.target.value)}
            placeholder="Describe your changes…"
            rows={4}
            className="text-xs"
          />
          <Label className="flex cursor-pointer items-center gap-2 text-xs font-normal">
            <Checkbox checked={draft} onCheckedChange={(v) => setDraft(v === true)} />
            <span>Create as draft pull request</span>
          </Label>
        </div>
        <DialogFooter>
          <Button variant="ghost" size="sm" onClick={() => onOpenChange(false)}>
            Cancel
          </Button>
          <Button
            size="sm"
            disabled={!title.trim() || !head.trim() || !base.trim()}
            onClick={() => {
              onSubmit({
                title: title.trim(),
                body: body.trim(),
                head: head.trim(),
                base: base.trim(),
                draft,
              });
              onOpenChange(false);
            }}
          >
            Open PR
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

export function HygieneDialog({
  open,
  hygiene,
  onOpenChange,
  onRunAction,
}: {
  open: boolean;
  hygiene: GitHygieneSummary;
  onOpenChange: (open: boolean) => void;
  onRunAction: (action: GitActionPayload) => Promise<unknown>;
}) {
  const [selectedBranches, setSelectedBranches] = useState<string[]>([]);
  const [forceGone, setForceGone] = useState(false);
  const wasOpenRef = useRef(false);

  useEffect(() => {
    if (open && !wasOpenRef.current) {
      setSelectedBranches(hygiene.mergedBranches.map((b) => b.name));
      setForceGone(false);
    }

    wasOpenRef.current = open;
  }, [hygiene.mergedBranches, open]);

  const toggle = (name: string) => {
    setSelectedBranches((prev) =>
      prev.includes(name) ? prev.filter((item) => item !== name) : [...prev, name],
    );
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-lg">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2">
            <IconTrash className="size-4" />
            <span>Branch &amp; Worktree Cleanup</span>
          </DialogTitle>
          <DialogDescription>
            Safely remove merged local branches, gone upstream branches, and stale worktrees.
          </DialogDescription>
        </DialogHeader>

        <div className="flex max-h-96 flex-col gap-4 overflow-y-auto text-xs">
          <div>
            <div className="mb-1.5 font-semibold">
              Merged Local Branches ({hygiene.mergedBranches.length})
            </div>
            {hygiene.mergedBranches.length === 0 ? (
              <div className="text-muted-foreground">No merged local branches to clean up.</div>
            ) : (
              <div className="flex flex-col gap-1">
                {hygiene.mergedBranches.map((b) => (
                  <Label
                    key={b.name}
                    className="flex cursor-pointer items-center gap-2 text-xs font-normal"
                  >
                    <Checkbox
                      checked={selectedBranches.includes(b.name)}
                      onCheckedChange={() => toggle(b.name)}
                    />
                    <span className="font-mono">{b.name}</span>
                  </Label>
                ))}
              </div>
            )}
          </div>

          {hygiene.goneBranches.length > 0 && (
            <div>
              <div className="mb-1.5 font-semibold">
                Gone Remote Tracking Branches ({hygiene.goneBranches.length})
              </div>
              <div className="flex flex-col gap-1">
                {hygiene.goneBranches.map((b) => (
                  <Label
                    key={b.name}
                    className="flex cursor-pointer items-center gap-2 text-xs font-normal"
                  >
                    <Checkbox
                      checked={selectedBranches.includes(b.name)}
                      onCheckedChange={() => toggle(b.name)}
                    />
                    <span className="font-mono">{b.name}</span>
                    <Badge variant="outline" className="text-[0.625rem]">
                      gone
                    </Badge>
                  </Label>
                ))}
              </div>
              <Label className="mt-2 flex cursor-pointer items-center gap-2 text-xs font-normal text-muted-foreground">
                <Checkbox checked={forceGone} onCheckedChange={(v) => setForceGone(v === true)} />
                <span>Force delete (-D) for squash-merged gone branches</span>
              </Label>
            </div>
          )}

          <div>
            <div className="mb-1.5 flex items-center justify-between font-semibold">
              <span>Linked Worktrees ({hygiene.removableWorktrees.length})</span>
              <Button
                variant="ghost"
                size="xs"
                onClick={() => void onRunAction({ op: "worktree.prune" })}
              >
                Prune metadata
              </Button>
            </div>
            {hygiene.removableWorktrees.length === 0 ? (
              <div className="text-muted-foreground">No linked worktrees found.</div>
            ) : (
              <div className="flex flex-col gap-1.5">
                {hygiene.removableWorktrees.map((wt) => (
                  <div
                    key={wt.path}
                    className="flex items-center justify-between gap-2 rounded border border-border p-2"
                  >
                    <div className="min-w-0 flex-1">
                      <div className="truncate font-mono">{wt.path}</div>
                      <div className="text-[0.6875rem] text-muted-foreground">
                        {wt.branch ?? "detached"} {wt.prunable ? "· prunable" : ""}
                      </div>
                    </div>
                    <Button
                      variant="ghost"
                      size="icon-xs"
                      aria-label={`Remove worktree ${wt.path}`}
                      className="text-destructive hover:text-destructive"
                      onClick={() =>
                        void onRunAction({
                          op: "worktree.remove",
                          path: wt.path,
                          force: wt.prunable,
                        })
                      }
                    >
                      <IconTrash className="size-3.5" />
                    </Button>
                  </div>
                ))}
              </div>
            )}
          </div>
        </div>

        <DialogFooter>
          <Button variant="ghost" size="sm" onClick={() => onOpenChange(false)}>
            Close
          </Button>
          <Button
            variant="destructive"
            size="sm"
            disabled={selectedBranches.length === 0}
            onClick={async () => {
              await onRunAction({
                op: "branches.cleanup",
                branches: selectedBranches,
                force: forceGone,
              });
              onOpenChange(false);
            }}
          >
            Delete {selectedBranches.length} branch{selectedBranches.length === 1 ? "" : "es"}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

export function ConfirmGitActionDialog({
  request,
  onClose,
  onConfirm,
}: {
  request: GitConfirmRequest | null;
  onClose: () => void;
  onConfirm: (req: GitConfirmRequest) => void;
}) {
  return (
    <AlertDialog open={request !== null} onOpenChange={(open) => !open && onClose()}>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>{request?.title}</AlertDialogTitle>
          <AlertDialogDescription>{request?.description}</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel onClick={onClose}>Cancel</AlertDialogCancel>
          <AlertDialogAction
            variant="destructive"
            onClick={() => {
              if (request) onConfirm(request);

              onClose();
            }}
          >
            {request?.confirmLabel ?? "Confirm"}
          </AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}
