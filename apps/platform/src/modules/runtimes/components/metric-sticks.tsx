import { cn } from "cn";

import { meterLevel } from "../machine-metrics";
import type { MeterLevel } from "../types";

const STICKS = 24;
const INDICES = Array.from({ length: STICKS }, (_, index) => index);

const fill: Record<MeterLevel, string> = {
  low: "bg-meter-low",
  busy: "bg-meter",
  high: "bg-destructive",
};

export function filledSticks(percent: number | null, count = STICKS) {
  if (percent === null || percent <= 0) return 0;

  const clamped = Math.min(100, percent);

  return Math.max(1, Math.round((clamped / 100) * count));
}

export function MetricSticks({
  percent,
  className,
}: {
  percent: number | null;
  className?: string;
}) {
  const level = meterLevel(percent);
  const active = filledSticks(percent);

  return (
    <span aria-hidden className={cn("flex h-3.5 w-full items-center justify-between", className)}>
      {INDICES.map((index) => (
        <span
          key={index}
          className={cn(
            "h-full w-[3px] rounded-full transition-colors",
            index < active ? fill[level] : "bg-muted-foreground/20",
          )}
        />
      ))}
    </span>
  );
}
