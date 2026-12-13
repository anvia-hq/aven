import { IconArrowRight, IconCheck, IconCircle } from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { cn } from "cn";

type Props = {
  hasComputer: boolean;
  hasRegisteredRunner: boolean;
  hasProvider: boolean;
  hasProject: boolean;
};

type Step = {
  key: string;
  done: boolean;
  title: string;
  description: string;
  to: "/settings/runtimes" | "/settings/providers" | "/projects";
  action: string;
};

export function SetupChecklist({
  hasComputer,
  hasRegisteredRunner,
  hasProvider,
  hasProject,
}: Props) {
  if (hasComputer && hasProvider && hasProject) return null;

  const steps: Step[] = [
    {
      key: "computer",
      done: hasComputer,
      title: hasRegisteredRunner ? "Bring your computer online" : "Connect a computer",
      description: hasRegisteredRunner
        ? "Your runner is offline. Start it on that machine or add another runner."
        : "Install a runner on this machine or a VM so agents have a place to work.",
      to: "/settings/runtimes",
      action: "Runtimes",
    },
    {
      key: "provider",
      done: hasProvider,
      title: "Add an AI provider",
      description: "Connect an AI provider or API key so agents can run.",
      to: "/settings/providers",
      action: "Providers",
    },
    {
      key: "project",
      done: hasProject,
      title: "Add a project",
      description: "Pick a folder on your computer or connect a GitHub repository.",
      to: "/projects",
      action: "Projects",
    },
  ];

  const remaining = steps.filter((step) => !step.done).length;

  return (
    <section
      aria-label="Finish setup"
      className="flex flex-col gap-2.5 rounded-xl border border-border bg-card/50 p-4"
    >
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-xs font-medium text-foreground">
          Finish setup to start your first thread
        </h2>
        <span className="text-xs text-muted-foreground tabular-nums">
          {steps.length - remaining}/{steps.length} done
        </span>
      </div>
      <ul className="flex flex-col divide-y divide-border/70">
        {steps.map((step) => (
          <li
            key={step.key}
            className="flex items-center justify-between gap-3 py-2 first:pt-0 last:pb-0"
          >
            <div className="flex min-w-0 items-start gap-2.5">
              {step.done ? (
                <IconCheck aria-hidden className="mt-0.5 size-4 shrink-0 text-success" />
              ) : (
                <IconCircle
                  aria-hidden
                  className="mt-0.5 size-4 shrink-0 text-muted-foreground/50"
                />
              )}
              <div className="flex min-w-0 flex-col">
                <span
                  className={cn(
                    "text-sm font-medium",
                    step.done ? "text-muted-foreground line-through" : "text-foreground",
                  )}
                >
                  {step.title}
                </span>
                {!step.done && (
                  <span className="text-xs text-muted-foreground">{step.description}</span>
                )}
              </div>
            </div>
            {!step.done && (
              <Link
                to={step.to}
                className="inline-flex shrink-0 items-center gap-1 rounded-md border border-border bg-background px-2.5 py-1 text-xs font-medium text-foreground transition-colors hover:bg-accent"
              >
                {step.action}
                <IconArrowRight aria-hidden className="size-3.5" />
              </Link>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}
