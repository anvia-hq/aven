import { cn } from "cn";

import { ActionTooltip } from "@/components/action-tooltip";
import { timeAgo } from "@/lib/format";

import { isStale, machineMetrics, meterLevel } from "../machine-metrics";
import type { MeterLevel, Runtime } from "../types";
import { MeterBar } from "./meter-bar";

const text: Record<MeterLevel, string> = {
  low: "text-foreground",
  busy: "text-meter",
  high: "text-destructive",
};

export function noLoadNote(runtime: Runtime) {
  if (!runtime.online) {
    return runtime.lastSeenAt ? `Offline, seen ${timeAgo(runtime.lastSeenAt, true)}` : "Offline";
  }

  if (runtime.outdated) return "Update the runner to see its load";

  return "Waiting for its load…";
}

export function MachineLoad({ runtime }: { runtime: Runtime }) {
  const stats = runtime.stats && !isStale(runtime.stats) ? runtime.stats : null;

  if (!stats)
    return <p className="truncate text-xs text-muted-foreground">{noLoadNote(runtime)}</p>;

  return (
    <div className="flex flex-col gap-1">
      <ul className="flex items-center gap-3">
        {machineMetrics(stats).map((metric) => (
          <ActionTooltip key={metric.key} label={`${metric.label}: ${metric.detail}`}>
            <li
              role="meter"
              tabIndex={0}
              aria-label={`${metric.label} of ${runtime.name}`}
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={metric.percent ?? undefined}
              aria-valuetext={
                metric.percent === null
                  ? `unknown (${metric.detail})`
                  : `${metric.percent}% (${metric.detail})`
              }
              data-level={meterLevel(metric.percent)}
              className="flex cursor-default items-center gap-1.5 rounded-sm text-xs tabular-nums outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
            >
              <MeterBar percent={metric.percent} />
              <span aria-hidden className="text-[10px] tracking-wide text-muted-foreground">
                {metric.short}
              </span>
              <span aria-hidden className={cn(text[meterLevel(metric.percent)])}>
                {metric.percent === null ? "–" : `${metric.percent}%`}
              </span>
            </li>
          </ActionTooltip>
        ))}
      </ul>
      <p className="text-xs text-muted-foreground">
        {stats.sandboxes} {stats.sandboxes === 1 ? "sandbox" : "sandboxes"} running
      </p>
    </div>
  );
}
