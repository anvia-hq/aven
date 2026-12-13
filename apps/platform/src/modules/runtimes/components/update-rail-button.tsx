import { DEFAULT_RELEASES_URL } from "@aven/protocol/release";
import {
  IconArrowRight,
  IconCheck,
  IconCircleArrowUp,
  IconCopy,
  IconDeviceDesktop,
  IconExternalLink,
  IconLoader2,
  IconServer,
} from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { cn } from "cn";
import { useEffect, useRef, useState, type ReactNode } from "react";

import { Button } from "@aven/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@aven/ui/dialog";
import { Tooltip, TooltipContent, TooltipTrigger } from "@aven/ui/tooltip";
import { useClipboard } from "@aven/ui/use-clipboard";
import { usePlatformConfig } from "@/modules/platform/hooks/use-platform-config";

import { useRuntimes } from "../hooks/use-runtimes";
import type { Runtime } from "../types";
import { summarizeUpdates } from "../update-status";
import { updateEnd } from "../updating";

const UPDATE_COMMAND = "aven update";

function releaseNotesUrl(version: string | null) {
  return version ? `${DEFAULT_RELEASES_URL}/tag/v${version}` : `${DEFAULT_RELEASES_URL}/latest`;
}

function VersionStep({ from, to }: { from: string | null; to: string | null }) {
  if (!from && !to) return null;

  return (
    <span className="flex min-w-0 items-center gap-1.5 font-mono text-xs tabular-nums">
      {from && <span className="truncate text-muted-foreground/75">v{from}</span>}
      {from && to && (
        <IconArrowRight aria-hidden className="size-3 shrink-0 text-muted-foreground/50" />
      )}
      {to && <span className="truncate font-medium text-foreground/90">v{to}</span>}
    </span>
  );
}

function UpdateCommandBox() {
  const { copied, copy } = useClipboard();

  return (
    <div className="flex items-center justify-between gap-2 rounded-lg bg-muted/60 px-3 py-2">
      <code className="font-mono text-xs text-foreground">{UPDATE_COMMAND}</code>
      <Button
        type="button"
        variant="ghost"
        size="xs"
        className="h-6 gap-1 px-2 text-xs text-muted-foreground hover:text-foreground"
        onClick={() => void copy(UPDATE_COMMAND)}
      >
        {copied ? <IconCheck className="size-3.5" /> : <IconCopy className="size-3.5" />}
        {copied ? "Copied" : "Copy"}
      </Button>
    </div>
  );
}

function UpdateTargetRow({
  icon,
  name,
  from,
  to,
  action,
}: {
  icon: ReactNode;
  name: string;
  from: string | null;
  to: string | null;
  action: ReactNode;
}) {
  return (
    <div className="flex items-center justify-between gap-3 px-3.5 py-3">
      <div className="flex min-w-0 items-center gap-3">
        <span
          aria-hidden
          className="flex size-8 shrink-0 items-center justify-center rounded-lg bg-muted/70 text-foreground/80"
        >
          {icon}
        </span>
        <div className="flex min-w-0 flex-col gap-0.5">
          <span className="truncate text-sm font-medium leading-tight text-foreground">{name}</span>
          <VersionStep from={from} to={to} />
        </div>
      </div>
      <div className="shrink-0">{action}</div>
    </div>
  );
}

function UpdatingPill() {
  return (
    <span className="inline-flex items-center gap-1.5 rounded-md bg-muted px-2.5 py-1 text-xs font-medium text-foreground">
      <IconLoader2 aria-hidden className="size-3 motion-safe:animate-spin" />
      Updating
    </span>
  );
}

function RunnerUpdateRow({
  runtime,
  canUpdate,
  updating,
  working,
  onUpdate,
}: {
  runtime: Runtime;
  canUpdate: boolean;
  updating: boolean;
  working: boolean;
  onUpdate: (runtime: Runtime) => void;
}) {
  const canSelfUpdate =
    canUpdate && runtime.online && runtime.canUpdate && Boolean(runtime.updateTo);

  function renderAction() {
    if (updating) return <UpdatingPill />;

    if (canSelfUpdate) {
      return (
        <Button
          type="button"
          variant="default"
          size="sm"
          className="h-7.5 px-3 text-xs"
          disabled={working}
          onClick={() => onUpdate(runtime)}
        >
          Update
        </Button>
      );
    }

    return (
      <span className="font-mono text-xs text-muted-foreground">
        {runtime.online ? UPDATE_COMMAND : "Offline"}
      </span>
    );
  }

  return (
    <UpdateTargetRow
      icon={
        runtime.host ? <IconDeviceDesktop className="size-4" /> : <IconServer className="size-4" />
      }
      name={runtime.name}
      from={runtime.build}
      to={runtime.updateTo}
      action={renderAction()}
    />
  );
}

function dialogSubtitle({
  hasServer,
  serverUpdating,
  canSelfUpdateServer,
  canUpdate,
  runnerCount,
}: {
  hasServer: boolean;
  serverUpdating: boolean;
  canSelfUpdateServer: boolean;
  canUpdate: boolean;
  runnerCount: number;
}) {
  if (hasServer && serverUpdating) {
    return "Restarting Aven with the new release. Back in a few seconds.";
  }

  if (hasServer && canSelfUpdateServer) {
    return "Restarts briefly. Skips while a run is active.";
  }

  if (hasServer) {
    return canUpdate
      ? "Run this command on the server machine to update."
      : "Ask an admin to update, or run this command on the server.";
  }

  if (runnerCount === 1) return "A connected computer is behind the latest release.";

  return `${runnerCount} connected computers are behind the latest release.`;
}

export function UpdateRailButton() {
  const { config } = usePlatformConfig();
  const { runtimes, canUpdate, update, isUpdating, asked, finishUpdating, updateWaitMs } =
    useRuntimes();
  const [open, setOpen] = useState(false);
  const [workingId, setWorkingId] = useState<string | null>(null);

  const askedRef = useRef(asked);
  askedRef.current = asked;
  const finishRef = useRef(finishUpdating);
  finishRef.current = finishUpdating;
  const runtimesRef = useRef(runtimes);
  runtimesRef.current = runtimes;

  const activeWatchKey = runtimes
    .flatMap((runtime) => {
      const was = asked(runtime);
      return was ? [`${runtime.id}:${was.at}:${runtime.online}:${runtime.build ?? ""}`] : [];
    })
    .join("|");

  useEffect(() => {
    if (!activeWatchKey) return;

    const timers: ReturnType<typeof setTimeout>[] = [];
    const now = Date.now();

    for (const runtime of runtimesRef.current) {
      const was = askedRef.current(runtime);

      if (!was) continue;

      if (updateEnd(was, runtime, now) === "done") {
        finishRef.current(runtime);
        continue;
      }

      timers.push(
        setTimeout(
          () => {
            const current = runtimesRef.current.find((item) => item.id === runtime.id);

            if (current) finishRef.current(current);
          },
          Math.max(0, was.at + updateWaitMs - now),
        ),
      );
    }

    return () => {
      for (const timer of timers) clearTimeout(timer);
    };
  }, [activeWatchKey, updateWaitMs]);

  const summary = summarizeUpdates({ config, runtimes, isUpdating });

  if (!summary) return null;

  const serverRuntime = summary.server?.runtime;
  const serverUpdating = Boolean(serverRuntime && isUpdating(serverRuntime));
  const canSelfUpdateServer = Boolean(
    serverRuntime &&
    canUpdate &&
    serverRuntime.online &&
    serverRuntime.canUpdate &&
    serverRuntime.updateTo,
  );
  const notesUrl = releaseNotesUrl(summary.targetVersion);
  const subtitle = dialogSubtitle({
    hasServer: Boolean(summary.server),
    serverUpdating,
    canSelfUpdateServer,
    canUpdate,
    runnerCount: summary.runners.length,
  });

  async function handleUpdate(runtime: Runtime) {
    setWorkingId(runtime.id);
    await update(runtime);
    setWorkingId(null);
  }

  function renderServerAction() {
    if (serverUpdating) return <UpdatingPill />;

    if (canSelfUpdateServer && serverRuntime) {
      return (
        <Button
          type="button"
          variant="default"
          size="sm"
          className="h-7.5 px-3 text-xs"
          disabled={workingId === serverRuntime.id}
          onClick={() => void handleUpdate(serverRuntime)}
        >
          Update now
        </Button>
      );
    }

    if (!canUpdate && serverRuntime?.canUpdate) {
      return <span className="font-mono text-xs text-muted-foreground">Admin only</span>;
    }

    return <span className="font-mono text-xs text-muted-foreground">Manual</span>;
  }

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <Tooltip>
        <TooltipTrigger
          render={
            <DialogTrigger
              render={
                <Button
                  variant="ghost"
                  aria-label={summary.tooltip}
                  className="relative flex size-9 shrink-0 items-center justify-center rounded-xl p-0 text-muted-foreground outline-none transition-[color,background-color,transform] duration-200 hover:bg-accent hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-(--chrome) active:scale-95 motion-reduce:transition-none"
                />
              }
            />
          }
        >
          <IconCircleArrowUp className="size-[17px]" />
          <span
            aria-hidden="true"
            className={cn(
              "absolute top-1.5 right-1.5 size-1.5 rounded-full bg-info",
              summary.updating && "animate-pulse",
            )}
          />
        </TooltipTrigger>
        <TooltipContent side="right" sideOffset={10}>
          {summary.tooltip}
        </TooltipContent>
      </Tooltip>

      <DialogContent className="gap-0 overflow-hidden p-0 sm:max-w-md">
        <div className="flex flex-col gap-4 p-5">
          <DialogHeader className="gap-1.5 pr-7">
            <div className="flex items-center gap-2">
              <DialogTitle className="text-[15px] font-semibold tracking-tight">
                {summary.updating ? "Updating Aven" : "Update available"}
              </DialogTitle>
              {summary.targetVersion && (
                <span className="rounded-md bg-muted px-1.5 py-0.5 font-mono text-[11px] font-medium text-muted-foreground tabular-nums">
                  v{summary.targetVersion}
                </span>
              )}
            </div>
            <DialogDescription className="text-xs leading-relaxed text-muted-foreground">
              {subtitle}
            </DialogDescription>
          </DialogHeader>

          <div className="flex flex-col gap-2.5">
            {(summary.server || summary.runners.length > 0) && (
              <div className="divide-y divide-border/60 overflow-hidden rounded-xl border border-border/70 bg-(--chrome)">
                {summary.server && (
                  <UpdateTargetRow
                    icon={<IconServer className="size-4" />}
                    name="Control plane"
                    from={summary.server.from}
                    to={summary.server.to}
                    action={renderServerAction()}
                  />
                )}
                {summary.runners.map((runtime) => (
                  <RunnerUpdateRow
                    key={runtime.id}
                    runtime={runtime}
                    canUpdate={canUpdate}
                    updating={isUpdating(runtime)}
                    working={workingId === runtime.id}
                    onUpdate={(target) => void handleUpdate(target)}
                  />
                ))}
              </div>
            )}

            {summary.server && !serverUpdating && !canSelfUpdateServer && <UpdateCommandBox />}
          </div>
        </div>

        <div className="flex items-center justify-between gap-3 border-t border-border/60 bg-muted/25 px-5 py-3 text-xs text-muted-foreground">
          <a
            href={notesUrl}
            target="_blank"
            rel="noreferrer"
            className="inline-flex items-center gap-1 transition-colors hover:text-foreground"
          >
            Release notes
            <IconExternalLink className="size-3" aria-hidden />
          </a>
          {summary.runners.length > 0 && (
            <Link
              to="/settings/runtimes"
              className="transition-colors hover:text-foreground"
              onClick={() => setOpen(false)}
            >
              Manage computers
            </Link>
          )}
        </div>
      </DialogContent>
    </Dialog>
  );
}
