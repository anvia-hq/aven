import type { PlanTask, Thread } from "@/modules/threads/types";

import { BackgroundTasksCard } from "./background-tasks-card";
import { ContextCard } from "./context-card";
import { EnvironmentCard } from "./environment-card";
import { LimitsCard } from "./limits-card";
import { PlanOverviewCard } from "./plan-overview-card";
import { UsageCard } from "./usage-card";
import type { ThreadUsage } from "@aven/protocol/types";

export function OverviewColumn({
  thread,
  usage,
  synced,
  owned,
  onCompact,
  plan,
}: {
  thread: Thread;
  usage: ThreadUsage | null;
  synced: boolean;
  owned: boolean;
  onCompact?: { run: () => void; busy: boolean; disabled: boolean };
  plan?: { tasks: readonly PlanTask[]; live: boolean } | null;
}) {
  return (
    <aside
      aria-label="Overview"
      className="sticky top-14 mt-14 hidden max-h-[calc(var(--app-height)-3.5rem)] w-72 shrink-0 flex-col gap-3 self-start overflow-y-auto px-3 pt-1 pb-3 @4xl:flex"
    >
      {plan && <PlanOverviewCard tasks={plan.tasks} live={plan.live} />}
      <EnvironmentCard thread={thread} owned={owned} />
      {owned && (
        <BackgroundTasksCard
          threadId={thread.id}
          backend={thread.agentBackend}
          running={thread.running}
        />
      )}
      <ContextCard
        context={usage?.context}
        loading={!synced}
        onCompact={owned ? onCompact : undefined}
      />
      {thread.agentBackend === "claude" && <LimitsCard limits={usage?.limits} />}
      <UsageCard totals={usage?.totals} loading={!synced} />
    </aside>
  );
}
