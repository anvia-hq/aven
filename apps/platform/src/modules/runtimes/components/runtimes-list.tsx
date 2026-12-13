import { IconDeviceDesktop, IconServer, IconTrash } from "@tabler/icons-react";
import { cn } from "cn";

import { ActionTooltip } from "@/components/action-tooltip";
import { GithubMark } from "@/components/brand-icons";
import { Button } from "@aven/ui/button";
import { SettingsEmpty } from "@aven/ui/settings-section";
import { Skeleton } from "@aven/ui/skeleton";
import { timeAgo } from "@/lib/format";

import { githubModeNote } from "../github-mode";
import { useRuntimes } from "../hooks/use-runtimes";
import { isStale, machineMetrics } from "../machine-metrics";
import type { MachineMetric, Runtime } from "../types";
import { GithubRuntimeDialog } from "./github-runtime-dialog";
import { MetricSticks } from "./metric-sticks";
import { RenameRuntimeDialog } from "./rename-runtime-dialog";
import { RotateRuntimeDialog } from "./rotate-runtime-dialog";
import { UpdateRuntimeDialog } from "./update-runtime-dialog";

function Status({ runtime }: { runtime: Runtime }) {
  return (
    <span
      className={cn(
        "inline-flex shrink-0 items-center gap-1.5 text-xs font-medium",
        runtime.online ? "text-foreground/85" : "text-muted-foreground/75",
      )}
    >
      <span
        role="img"
        aria-label={runtime.online ? "Online" : "Offline"}
        className={cn(
          "size-1.5 rounded-full",
          runtime.online ? "animate-pulse bg-success" : "bg-muted-foreground/45",
        )}
      />
      {runtime.online ? "Online" : "Offline"}
    </span>
  );
}

function Metric({ metric, machine }: { metric: MachineMetric; machine: string }) {
  return (
    <div
      role="meter"
      aria-label={`${metric.label} of ${machine}`}
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={metric.percent ?? undefined}
      aria-valuetext={metric.percent === null ? "unknown" : `${metric.percent}%`}
      className="flex flex-col gap-2.5 px-4 py-3"
    >
      <div className="flex items-baseline justify-between gap-2">
        <div className="flex items-baseline gap-2">
          <span className="text-[10px] font-semibold tracking-wider text-muted-foreground/80 uppercase">
            {metric.short}
          </span>
          <span className="text-lg font-medium tracking-tight tabular-nums">
            {metric.percent ?? "–"}
            {metric.percent === null ? null : (
              <span className="ml-0.5 text-xs font-normal text-muted-foreground">%</span>
            )}
          </span>
        </div>
        <span className="min-w-0 truncate text-[11px] text-muted-foreground/75 tabular-nums">
          {metric.detail}
        </span>
      </div>
      <MetricSticks percent={metric.percent} />
    </div>
  );
}

export function RuntimesList() {
  const { runtimes: all, loaded, revoke, isOwnedByMe, canRename } = useRuntimes({ poll: true });
  const runtimes = all.filter((runtime) => !runtime.isCloud);

  if (!loaded) {
    return (
      <div className="flex flex-col gap-3">
        <Skeleton className="h-32 rounded-xl" />
        <Skeleton className="h-24 rounded-xl" />
      </div>
    );
  }

  if (runtimes.length === 0) return <SettingsEmpty>No runtimes yet.</SettingsEmpty>;

  return (
    <ul aria-label="Runtimes" className="flex flex-col gap-3">
      {runtimes.map((runtime) => (
        <RuntimeCard
          key={runtime.id}
          runtime={runtime}
          canRename={canRename(runtime)}
          ownedByMe={isOwnedByMe(runtime)}
          onRevoke={() => void revoke(runtime)}
        />
      ))}
    </ul>
  );
}

function RuntimeCard({
  runtime,
  canRename,
  ownedByMe,
  onRevoke,
}: {
  runtime: Runtime;
  canRename: boolean;
  ownedByMe: boolean;
  onRevoke: () => void;
}) {
  const stats = runtime.stats && !isStale(runtime.stats) ? runtime.stats : null;
  const metrics = stats ? machineMetrics(stats) : [];
  const metaParts: string[] = [];

  if (runtime.build) metaParts.push(`v${runtime.build}`);

  metaParts.push(runtime.lastSeenAt ? `Seen ${timeAgo(runtime.lastSeenAt, true)}` : "Never seen");

  if (stats) {
    metaParts.push(`${stats.sandboxes} ${stats.sandboxes === 1 ? "sandbox" : "sandboxes"}`);
  }

  return (
    <li
      aria-label={runtime.name}
      className="overflow-hidden rounded-xl border border-border/70 bg-(--chrome) transition-colors hover:border-foreground/15"
    >
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2.5 px-4 py-3.5">
        <div className="flex min-w-0 flex-1 items-center gap-3">
          <span
            aria-hidden
            className={cn(
              "flex size-9 shrink-0 items-center justify-center rounded-lg bg-muted/65",
              runtime.online ? "text-foreground/80" : "text-muted-foreground/70",
            )}
          >
            {runtime.host ? (
              <IconDeviceDesktop className="size-4" />
            ) : (
              <IconServer className="size-4" />
            )}
          </span>
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-2">
              <span className="truncate text-sm font-semibold tracking-tight text-foreground">
                {runtime.name}
              </span>
              <Status runtime={runtime} />
              {runtime.ownerId === null && (
                <ActionTooltip label="Built-in runner of the control plane">
                  <span
                    role="img"
                    tabIndex={0}
                    aria-label="Built in"
                    className="inline-flex shrink-0 cursor-default items-center rounded-md bg-muted px-1.5 py-0.5 text-[11px] font-medium text-muted-foreground"
                  >
                    Built in
                  </span>
                </ActionTooltip>
              )}
            </div>
            <p className="mt-0.5 truncate text-xs text-muted-foreground tabular-nums">
              {metaParts.map((part, index) => (
                <span key={part}>
                  {index > 0 && <span className="mx-1.5 text-muted-foreground/50">·</span>}
                  <span className={index === 0 && runtime.build ? "font-mono" : undefined}>
                    {part}
                  </span>
                </span>
              ))}
            </p>
          </div>
        </div>

        <div className="flex shrink-0 items-center gap-2">
          <UpdateRuntimeDialog runtime={runtime} />
          <div className="flex items-center gap-0.5 text-muted-foreground [&_button]:text-muted-foreground [&_button:hover]:text-foreground">
            {canRename && <GithubRuntimeDialog runtime={runtime} />}
            {canRename && <RenameRuntimeDialog runtime={runtime} />}
            {ownedByMe && (
              <>
                <RotateRuntimeDialog runtime={runtime} />
                <ActionTooltip label="Revoke runner">
                  <Button
                    variant="ghost"
                    size="icon-sm"
                    aria-label={`Revoke ${runtime.name}`}
                    className="hover:text-destructive!"
                    onClick={onRevoke}
                  >
                    <IconTrash />
                  </Button>
                </ActionTooltip>
              </>
            )}
          </div>
        </div>
      </div>

      {metrics.length > 0 && (
        <div className="grid grid-cols-1 divide-y divide-border/50 border-t border-border/60 bg-background/30 md:grid-cols-3 md:divide-x md:divide-y-0">
          {metrics.map((metric) => (
            <Metric key={metric.key} metric={metric} machine={runtime.name} />
          ))}
        </div>
      )}

      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1.5 border-t border-border/60 bg-muted/20 px-4 py-2 text-xs text-muted-foreground">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
          {runtime.host && (
            <ActionTooltip
              label="Runs directly on this computer with no sandbox, as the local user"
              className="max-w-72"
            >
              <span tabIndex={0} className="inline-flex cursor-default items-center gap-1.5">
                <IconDeviceDesktop aria-hidden className="size-3.5 text-muted-foreground/75" />
                This computer
              </span>
            </ActionTooltip>
          )}
          <ActionTooltip
            label={githubModeNote(runtime.githubMode, runtime.github)}
            className="max-w-72"
          >
            <span tabIndex={0} className="inline-flex cursor-default items-center gap-1.5">
              <GithubMark aria-hidden className="size-3.5 text-muted-foreground/75" />
              {runtime.githubMode === "person" ? "GitHub: each person" : "GitHub: this machine"}
            </span>
          </ActionTooltip>
        </div>

        <div className="flex items-center gap-3">
          {runtime.updateTo && (
            <ActionTooltip label="Update it here, or run `aven update` on that machine">
              <span
                tabIndex={0}
                className="cursor-default font-mono text-[11px] text-foreground/80 tabular-nums"
              >
                v{runtime.updateTo} available
              </span>
            </ActionTooltip>
          )}
          {metrics.length === 0 && runtime.online && (
            <span className="text-muted-foreground/75">Waiting for load…</span>
          )}
        </div>
      </div>
    </li>
  );
}
