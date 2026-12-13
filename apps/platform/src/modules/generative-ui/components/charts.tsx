import type { ShowChartInput } from "@anvia/core/ui";
import type { RichChartInput } from "@aven/generative-ui/components";
import { Button } from "@aven/ui/button";
import { cn } from "cn";
import { useMemo, useState } from "react";
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  ComposedChart,
  Line,
  LineChart,
  Pie,
  PieChart,
  PolarAngleAxis,
  PolarGrid,
  Radar,
  RadarChart,
  ReferenceLine,
  ResponsiveContainer,
  Scatter,
  ScatterChart,
  Tooltip,
  XAxis,
  YAxis,
} from "recharts";

const PALETTE = [
  "var(--graph-1)",
  "var(--graph-2)",
  "var(--graph-3)",
  "var(--graph-4)",
  "var(--graph-5)",
  "var(--graph-6)",
] as const;

const COLOR_MAP: Record<string, string> = {
  "chart-1": "var(--graph-1)",
  "chart-2": "var(--graph-2)",
  "chart-3": "var(--graph-3)",
  "chart-4": "var(--graph-4)",
  "chart-5": "var(--graph-5)",
};

function colorFor(index: number, token?: string) {
  if (token && COLOR_MAP[token]) return COLOR_MAP[token];

  return PALETTE[index % PALETTE.length]!;
}

function formatAxisValue(value: unknown, prefix = "", suffix = "") {
  if (typeof value !== "number" || !Number.isFinite(value)) return String(value ?? "");

  const formatted = new Intl.NumberFormat("en-US", {
    notation: Math.abs(value) >= 10_000 ? "compact" : "standard",
    maximumFractionDigits: 2,
  }).format(value);
  return `${prefix}${formatted}${suffix}`;
}

function tooltipStyle() {
  return {
    backgroundColor: "var(--popover)",
    borderColor: "var(--border)",
    borderRadius: "8px",
    color: "var(--popover-foreground)",
    fontSize: "12px",
    boxShadow: "0 6px 20px -4px color-mix(in oklab, var(--foreground) 18%, transparent)",
  };
}

export function ShowChartView({ input }: { input: ShowChartInput }) {
  return (
    <RichChartView
      input={{
        kind: input.kind,
        title: input.title,
        labels: input.labels,
        series: input.series,
      }}
    />
  );
}

export function RichChartView({ input }: { input: RichChartInput }) {
  const [hidden, setHidden] = useState<ReadonlySet<string>>(() => new Set());
  const height = input.height ?? 260;
  const prefix = input.prefix ?? "";
  const suffix = input.suffix ?? "";

  const toggleSeries = (label: string) => {
    setHidden((prev) => {
      const next = new Set(prev);

      if (next.has(label)) next.delete(label);
      else if (next.size < input.series.length - 1) next.add(label);

      return next;
    });
  };

  const visibleSeries = useMemo(
    () =>
      input.series.flatMap((entry, index) => (hidden.has(entry.label) ? [] : [{ entry, index }])),
    [input.series, hidden],
  );

  const categoricalData = useMemo(() => {
    const count = Math.max(
      input.labels?.length ?? 0,
      ...input.series.map((entry) => entry.values.length),
      0,
    );
    return Array.from({ length: count }, (_, idx) => {
      const row: Record<string, string | number> = {
        name: input.labels?.[idx] ?? String(idx + 1),
      };
      for (const entry of input.series) {
        const value = entry.values[idx];

        if (value !== undefined && Number.isFinite(value)) row[entry.label] = value;
      }
      return row;
    });
  }, [input.labels, input.series]);

  const pieData = useMemo(() => {
    const first = input.series[0];

    if (!first) return [];

    return first.values.map((value, idx) => ({
      name: input.labels?.[idx] ?? `Item ${idx + 1}`,
      value,
      color: colorFor(idx),
    }));
  }, [input.labels, input.series]);

  const axisTick = { fill: "var(--muted-foreground)", fontSize: 11 };
  const gridStroke = "var(--border)";
  const valueFormatter = (val: unknown) => formatAxisValue(val, prefix, suffix);

  let chart: React.ReactNode;

  if (input.kind === "pie" || input.kind === "donut") {
    chart = (
      <PieChart>
        <Pie
          data={pieData}
          dataKey="value"
          nameKey="name"
          cx="50%"
          cy="50%"
          innerRadius={input.kind === "donut" ? "52%" : 0}
          outerRadius="78%"
          paddingAngle={2}
          stroke="var(--card)"
          strokeWidth={2}
        >
          {pieData.map((entry) => (
            <Cell key={entry.name} fill={entry.color} />
          ))}
        </Pie>
        <Tooltip contentStyle={tooltipStyle()} formatter={valueFormatter} />
      </PieChart>
    );
  } else if (input.kind === "radar") {
    chart = (
      <RadarChart data={categoricalData}>
        <PolarGrid stroke={gridStroke} strokeOpacity={0.6} />
        <PolarAngleAxis dataKey="name" tick={axisTick} />
        <Tooltip contentStyle={tooltipStyle()} formatter={valueFormatter} />
        {visibleSeries.map(({ entry, index }) => {
          const color = colorFor(index, entry.color);
          return (
            <Radar
              key={entry.label}
              name={entry.label}
              dataKey={entry.label}
              stroke={color}
              fill={color}
              fillOpacity={0.22}
              strokeWidth={2}
            />
          );
        })}
      </RadarChart>
    );
  } else if (input.kind === "scatter") {
    chart = (
      <ScatterChart margin={{ top: 8, right: 16, left: 4, bottom: 4 }}>
        <CartesianGrid stroke={gridStroke} strokeDasharray="3 3" strokeOpacity={0.5} />
        <XAxis type="number" dataKey="x" tick={axisTick} axisLine={false} tickLine={false} />
        <YAxis
          type="number"
          dataKey="y"
          tick={axisTick}
          axisLine={false}
          tickLine={false}
          tickFormatter={valueFormatter}
        />
        <Tooltip contentStyle={tooltipStyle()} />
        {visibleSeries.map(({ entry, index }) => {
          const points = entry.values.map((y, pointIdx) => ({
            x: entry.xValues?.[pointIdx] ?? pointIdx + 1,
            y,
          }));
          return (
            <Scatter
              key={entry.label}
              name={entry.label}
              data={points}
              fill={colorFor(index, entry.color)}
            />
          );
        })}
      </ScatterChart>
    );
  } else if (input.kind === "area") {
    chart = (
      <AreaChart data={categoricalData} margin={{ top: 8, right: 12, left: 4, bottom: 4 }}>
        <CartesianGrid
          stroke={gridStroke}
          strokeDasharray="3 3"
          strokeOpacity={0.5}
          vertical={false}
        />
        <XAxis dataKey="name" tick={axisTick} axisLine={false} tickLine={false} />
        <YAxis
          tick={axisTick}
          axisLine={false}
          tickLine={false}
          width={48}
          tickFormatter={valueFormatter}
        />
        <Tooltip contentStyle={tooltipStyle()} formatter={valueFormatter} />
        {input.referenceLine && (
          <ReferenceLine
            y={input.referenceLine.value}
            stroke="var(--muted-foreground)"
            strokeDasharray="4 4"
            label={{
              value: input.referenceLine.label ?? "",
              fill: "var(--muted-foreground)",
              fontSize: 11,
              position: "insideTopRight",
            }}
          />
        )}
        {visibleSeries.map(({ entry, index }) => {
          const color = colorFor(index, entry.color);
          return (
            <Area
              key={entry.label}
              type="monotone"
              dataKey={entry.label}
              stroke={color}
              fill={color}
              fillOpacity={0.18}
              strokeWidth={2}
            />
          );
        })}
      </AreaChart>
    );
  } else if (input.kind === "bar" || input.kind === "stacked_bar") {
    const stackId = input.kind === "stacked_bar" ? "stack" : undefined;
    chart = (
      <BarChart data={categoricalData} margin={{ top: 8, right: 12, left: 4, bottom: 4 }}>
        <CartesianGrid
          stroke={gridStroke}
          strokeDasharray="3 3"
          strokeOpacity={0.5}
          vertical={false}
        />
        <XAxis dataKey="name" tick={axisTick} axisLine={false} tickLine={false} />
        <YAxis
          tick={axisTick}
          axisLine={false}
          tickLine={false}
          width={48}
          tickFormatter={valueFormatter}
        />
        <Tooltip contentStyle={tooltipStyle()} formatter={valueFormatter} />
        {input.referenceLine && (
          <ReferenceLine
            y={input.referenceLine.value}
            stroke="var(--muted-foreground)"
            strokeDasharray="4 4"
            label={{
              value: input.referenceLine.label ?? "",
              fill: "var(--muted-foreground)",
              fontSize: 11,
              position: "insideTopRight",
            }}
          />
        )}
        {visibleSeries.map(({ entry, index }) => (
          <Bar
            key={entry.label}
            dataKey={entry.label}
            stackId={stackId}
            fill={colorFor(index, entry.color)}
            radius={stackId ? [0, 0, 0, 0] : [4, 4, 0, 0]}
          />
        ))}
      </BarChart>
    );
  } else if (input.kind === "composed") {
    chart = (
      <ComposedChart data={categoricalData} margin={{ top: 8, right: 12, left: 4, bottom: 4 }}>
        <CartesianGrid
          stroke={gridStroke}
          strokeDasharray="3 3"
          strokeOpacity={0.5}
          vertical={false}
        />
        <XAxis dataKey="name" tick={axisTick} axisLine={false} tickLine={false} />
        <YAxis
          tick={axisTick}
          axisLine={false}
          tickLine={false}
          width={48}
          tickFormatter={valueFormatter}
        />
        <Tooltip contentStyle={tooltipStyle()} formatter={valueFormatter} />
        {input.referenceLine && (
          <ReferenceLine
            y={input.referenceLine.value}
            stroke="var(--muted-foreground)"
            strokeDasharray="4 4"
            label={{
              value: input.referenceLine.label ?? "",
              fill: "var(--muted-foreground)",
              fontSize: 11,
              position: "insideTopRight",
            }}
          />
        )}
        {visibleSeries.map(({ entry, index }) => {
          const color = colorFor(index, entry.color);
          const seriesKind = entry.kind ?? (index === 0 ? "bar" : "line");

          if (seriesKind === "bar") {
            return (
              <Bar key={entry.label} dataKey={entry.label} fill={color} radius={[4, 4, 0, 0]} />
            );
          }

          if (seriesKind === "area") {
            return (
              <Area
                key={entry.label}
                type="monotone"
                dataKey={entry.label}
                stroke={color}
                fill={color}
                fillOpacity={0.16}
                strokeWidth={2}
              />
            );
          }

          return (
            <Line
              key={entry.label}
              type="monotone"
              dataKey={entry.label}
              stroke={color}
              strokeWidth={2}
              dot={{ r: 3 }}
            />
          );
        })}
      </ComposedChart>
    );
  } else {
    chart = (
      <LineChart data={categoricalData} margin={{ top: 8, right: 12, left: 4, bottom: 4 }}>
        <CartesianGrid
          stroke={gridStroke}
          strokeDasharray="3 3"
          strokeOpacity={0.5}
          vertical={false}
        />
        <XAxis dataKey="name" tick={axisTick} axisLine={false} tickLine={false} />
        <YAxis
          tick={axisTick}
          axisLine={false}
          tickLine={false}
          width={48}
          tickFormatter={valueFormatter}
        />
        <Tooltip contentStyle={tooltipStyle()} formatter={valueFormatter} />
        {input.referenceLine && (
          <ReferenceLine
            y={input.referenceLine.value}
            stroke="var(--muted-foreground)"
            strokeDasharray="4 4"
            label={{
              value: input.referenceLine.label ?? "",
              fill: "var(--muted-foreground)",
              fontSize: 11,
              position: "insideTopRight",
            }}
          />
        )}
        {visibleSeries.map(({ entry, index }) => (
          <Line
            key={entry.label}
            type="monotone"
            dataKey={entry.label}
            stroke={colorFor(index, entry.color)}
            strokeWidth={2}
            dot={{ r: 3 }}
            activeDot={{ r: 5 }}
          />
        ))}
      </LineChart>
    );
  }

  return (
    <figure
      className="flex min-w-0 flex-col gap-3 rounded-lg border bg-card/70 p-3.5"
      data-ui-component="chart"
    >
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <figcaption className="text-sm font-semibold text-foreground">{input.title}</figcaption>
          {input.subtitle && <p className="text-xs text-muted-foreground">{input.subtitle}</p>}
        </div>
        {input.series.length > 1 && input.kind !== "pie" && input.kind !== "donut" && (
          <div className="flex flex-wrap items-center gap-1">
            {input.series.map((entry, idx) => {
              const isHidden = hidden.has(entry.label);
              return (
                <Button
                  key={entry.label}
                  type="button"
                  size="xs"
                  variant="ghost"
                  onClick={() => toggleSeries(entry.label)}
                  className={cn(
                    "h-6 gap-1.5 rounded-full px-2 text-[11px]",
                    isHidden && "opacity-40 line-through",
                  )}
                >
                  <span
                    aria-hidden
                    className="size-2 rounded-full"
                    style={{ backgroundColor: colorFor(idx, entry.color) }}
                  />
                  <span>{entry.label}</span>
                </Button>
              );
            })}
          </div>
        )}
      </div>
      <div style={{ width: "100%", height }}>
        <ResponsiveContainer width="100%" height="100%">
          {chart}
        </ResponsiveContainer>
      </div>
      {(input.kind === "pie" || input.kind === "donut") && pieData.length > 0 && (
        <div className="flex flex-wrap items-center gap-3 pt-1 text-xs text-muted-foreground">
          {pieData.map((entry) => (
            <span key={entry.name} className="inline-flex items-center gap-1.5">
              <span
                aria-hidden
                className="size-2 rounded-full"
                style={{ backgroundColor: entry.color }}
              />
              <span className="text-foreground">{entry.name}</span>
              <span className="tabular-nums">{valueFormatter(entry.value)}</span>
            </span>
          ))}
        </div>
      )}
    </figure>
  );
}
