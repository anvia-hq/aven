import { cn } from "cn";

import { TaskGlyph } from "@/modules/threads/components/plan-card";
import type { PlanTask } from "@/modules/threads/types";

import { OverviewCard } from "./overview-card";

export function PlanOverviewCard({ tasks, live }: { tasks: readonly PlanTask[]; live: boolean }) {
  if (tasks.length === 0) return null;

  const done = tasks.filter((task) => task.status === "completed").length;
  const active = tasks.find((task) => task.status === "in_progress");

  return (
    <OverviewCard
      title="Plan"
      summary={active ? `${done}/${tasks.length} · ${active.content}` : `${done}/${tasks.length}`}
    >
      <p className="text-xs leading-4 text-muted-foreground tabular-nums">
        {done} of {tasks.length} done
      </p>
      <ul className="flex flex-col gap-1.5">
        {tasks.map((task, index) => (
          <li key={index} className="flex items-start gap-2 text-xs leading-4.5">
            <TaskGlyph status={task.status} live={live} />
            <span
              className={cn(
                task.status === "completed" && "text-muted-foreground line-through",
                task.status === "in_progress" && "font-medium text-foreground",
                task.status === "pending" && "text-muted-foreground",
              )}
            >
              {task.content}
            </span>
          </li>
        ))}
      </ul>
    </OverviewCard>
  );
}
