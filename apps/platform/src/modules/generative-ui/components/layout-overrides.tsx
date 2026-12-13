import type { ComposedLayoutOverrides } from "@anvia/react/ui";
import { IconArrowDownRight, IconArrowUpRight, IconMinus } from "@tabler/icons-react";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@aven/ui/card";
import { Checkbox } from "@aven/ui/checkbox";
import { Input } from "@aven/ui/input";
import { Label } from "@aven/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";
import { Separator } from "@aven/ui/separator";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@aven/ui/tabs";
import { Textarea } from "@aven/ui/textarea";
import { cn } from "cn";
import { useId } from "react";

const GAP_CLASS = {
  sm: "gap-2",
  md: "gap-3",
  lg: "gap-5",
} as const;

const GRID_COLS_CLASS = {
  1: "grid-cols-1",
  2: "grid-cols-1 sm:grid-cols-2",
  3: "grid-cols-1 sm:grid-cols-2 lg:grid-cols-3",
  4: "grid-cols-1 sm:grid-cols-2 lg:grid-cols-4",
} as const;

const BADGE_TONE_CLASS = {
  neutral: "border-border bg-muted/60 text-muted-foreground",
  info: "border-info/30 bg-info/10 text-info",
  success: "border-success/30 bg-success/10 text-success",
  warning: "border-meter/30 bg-meter/10 text-meter",
  danger: "border-destructive/30 bg-destructive/10 text-destructive",
} as const;

const BUTTON_VARIANT = {
  primary: "default",
  secondary: "outline",
  ghost: "ghost",
  danger: "destructive",
} as const;

function AvenInputOverride({
  name,
  label,
  inputType = "text",
  placeholder,
  value,
  error,
  onChange,
  disabled,
}: Parameters<NonNullable<ComposedLayoutOverrides["input"]>>[0] & { disabled?: boolean }) {
  const id = useId();
  const errorId = `${id}-error`;

  return (
    <div className="flex min-w-0 flex-col gap-1.5" data-ui-component="input">
      {label !== undefined && (
        <Label htmlFor={id} className="text-xs font-medium text-foreground">
          {label}
        </Label>
      )}
      {inputType === "textarea" ? (
        <Textarea
          id={id}
          name={name}
          placeholder={placeholder}
          value={value}
          disabled={disabled}
          aria-invalid={error !== undefined}
          aria-describedby={error !== undefined ? errorId : undefined}
          onChange={(event) => onChange(event.target.value)}
          className="min-h-20 text-sm"
        />
      ) : (
        <Input
          id={id}
          name={name}
          type={inputType}
          placeholder={placeholder}
          value={value}
          disabled={disabled}
          aria-invalid={error !== undefined}
          aria-describedby={error !== undefined ? errorId : undefined}
          onChange={(event) => onChange(event.target.value)}
        />
      )}
      {error !== undefined && (
        <span id={errorId} role="alert" className="text-xs text-destructive">
          {error}
        </span>
      )}
    </div>
  );
}

function AvenSelectOverride({
  name,
  label,
  options,
  value,
  error,
  onChange,
  disabled,
}: Parameters<NonNullable<ComposedLayoutOverrides["select"]>>[0] & { disabled?: boolean }) {
  const id = useId();
  const errorId = `${id}-error`;
  const current = options.find((opt) => opt.value === value);

  return (
    <div className="flex min-w-0 flex-col gap-1.5" data-ui-component="select">
      {label !== undefined && (
        <Label htmlFor={id} className="text-xs font-medium text-foreground">
          {label}
        </Label>
      )}
      <Select
        name={name}
        value={value}
        disabled={disabled}
        onValueChange={(next) => {
          if (typeof next === "string") onChange(next);
        }}
      >
        <SelectTrigger
          id={id}
          aria-invalid={error !== undefined}
          aria-describedby={error !== undefined ? errorId : undefined}
          className="w-full"
        >
          <SelectValue>{current?.label ?? value}</SelectValue>
        </SelectTrigger>
        <SelectContent>
          {options.map((opt, index) => (
            <SelectItem key={`${opt.value}-${index}`} value={opt.value}>
              {opt.label}
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
      {error !== undefined && (
        <span id={errorId} role="alert" className="text-xs text-destructive">
          {error}
        </span>
      )}
    </div>
  );
}

function AvenCheckboxOverride({
  name,
  label,
  checked,
  error,
  onChange,
  disabled,
}: Parameters<NonNullable<ComposedLayoutOverrides["checkbox"]>>[0] & { disabled?: boolean }) {
  const id = useId();
  const errorId = `${id}-error`;

  return (
    <div className="flex min-w-0 flex-col gap-1" data-ui-component="checkbox">
      <div className="flex items-center gap-2">
        <Checkbox
          id={id}
          name={name}
          checked={checked}
          disabled={disabled}
          aria-invalid={error !== undefined}
          aria-describedby={error !== undefined ? errorId : undefined}
          onCheckedChange={(next) => onChange(Boolean(next))}
        />
        <Label htmlFor={id} className="cursor-pointer text-sm font-normal text-foreground">
          {label}
        </Label>
      </div>
      {error !== undefined && (
        <span id={errorId} role="alert" className="text-xs text-destructive">
          {error}
        </span>
      )}
    </div>
  );
}

export function createAvenLayoutOverrides(options: {
  disabled?: boolean;
}): ComposedLayoutOverrides {
  const { disabled = false } = options;

  return {
    stack: ({ direction = "vertical", gap = "md", children, className }) => (
      <div
        data-ui-component="stack"
        className={cn(
          "flex min-w-0",
          direction === "horizontal" ? "flex-row flex-wrap items-center" : "flex-col",
          GAP_CLASS[gap],
          className,
        )}
      >
        {children}
      </div>
    ),
    grid: ({ columns = 2, gap = "md", children, className }) => (
      <div
        data-ui-component="grid"
        className={cn("grid min-w-0", GRID_COLS_CLASS[columns], GAP_CLASS[gap], className)}
      >
        {children}
      </div>
    ),
    card: ({ title, subtitle, children, className }) => (
      <Card
        size="sm"
        className={cn("min-w-0 bg-card/70 shadow-none", className)}
        data-ui-component="card"
      >
        {(title !== undefined || subtitle !== undefined) && (
          <CardHeader className="pb-2">
            {title !== undefined && (
              <CardTitle className="text-sm font-semibold">{title}</CardTitle>
            )}
            {subtitle !== undefined && (
              <CardDescription className="text-xs text-muted-foreground">
                {subtitle}
              </CardDescription>
            )}
          </CardHeader>
        )}
        <CardContent className="flex min-w-0 flex-col gap-3">{children}</CardContent>
      </Card>
    ),
    text: ({ text, variant = "body", className }) => {
      if (variant === "heading") {
        return (
          <h3 className={cn("text-sm font-semibold tracking-tight text-foreground", className)}>
            {text}
          </h3>
        );
      }

      return (
        <p
          className={cn(
            "text-sm leading-relaxed",
            variant === "muted" ? "text-xs text-muted-foreground" : "text-foreground",
            className,
          )}
        >
          {text}
        </p>
      );
    },
    metric: ({ label, value, change, trend = "neutral", className }) => {
      let trendColor = "text-muted-foreground";

      if (trend === "up") trendColor = "text-success";
      else if (trend === "down") trendColor = "text-destructive";

      return (
        <div
          data-ui-component="metric"
          className={cn(
            "flex min-w-0 flex-col gap-1 rounded-lg border bg-background/60 px-3 py-2.5",
            className,
          )}
        >
          <span className="text-[11px] font-medium tracking-wide text-muted-foreground uppercase">
            {label}
          </span>
          <strong className="text-xl font-semibold tracking-tight text-foreground tabular-nums">
            {value}
          </strong>
          {change !== undefined && (
            <span className={cn("inline-flex items-center gap-1 text-xs font-medium", trendColor)}>
              {trend === "up" && <IconArrowUpRight className="size-3.5" aria-hidden />}
              {trend === "down" && <IconArrowDownRight className="size-3.5" aria-hidden />}
              {trend === "neutral" && <IconMinus className="size-3" aria-hidden />}
              <span>{change}</span>
            </span>
          )}
        </div>
      );
    },
    badge: ({ text, tone = "neutral", className }) => (
      <Badge
        variant="outline"
        className={cn("w-fit text-[11px] font-medium", BADGE_TONE_CLASS[tone], className)}
      >
        {text}
      </Badge>
    ),
    divider: ({ label, className }) =>
      label !== undefined ? (
        <div className={cn("flex items-center gap-2 py-0.5", className)} role="separator">
          <Separator className="flex-1" />
          <span className="text-[11px] font-medium text-muted-foreground">{label}</span>
          <Separator className="flex-1" />
        </div>
      ) : (
        <Separator className={className} />
      ),
    tabs: ({ tabs, defaultTabId, activeTabId, onTabChange, className }) => {
      const initial = tabs.find((tab) => tab.id === defaultTabId)?.id ?? tabs[0]?.id ?? "";
      return (
        <Tabs
          value={activeTabId ?? initial}
          onValueChange={(next) => {
            if (typeof next === "string") onTabChange?.(next);
          }}
          className={cn("min-w-0 flex-col gap-3", className)}
        >
          <TabsList className="h-9 max-w-full overflow-x-auto">
            {tabs.map((tab) => (
              <TabsTrigger key={tab.id} value={tab.id} className="px-3">
                {tab.label}
              </TabsTrigger>
            ))}
          </TabsList>
          {tabs.map((tab) => (
            <TabsContent key={tab.id} value={tab.id} className="min-w-0">
              {tab.content}
            </TabsContent>
          ))}
        </Tabs>
      );
    },
    button: ({ label, variant = "secondary", onClick, className }) => (
      <Button
        type="button"
        size="sm"
        variant={BUTTON_VARIANT[variant]}
        disabled={disabled}
        onClick={onClick}
        className={cn("w-fit", className)}
      >
        {label}
      </Button>
    ),
    input: (props) => <AvenInputOverride {...props} disabled={disabled} />,
    select: (props) => <AvenSelectOverride {...props} disabled={disabled} />,
    checkbox: (props) => <AvenCheckboxOverride {...props} disabled={disabled} />,
  };
}
