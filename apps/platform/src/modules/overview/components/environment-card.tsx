import { IconDeviceDesktop, IconFolder, IconGitBranch } from "@tabler/icons-react";
import { GithubMark } from "@/components/brand-icons";
import type { ReactNode } from "react";
import { threadBranch } from "@aven/protocol/thread-branch";

import { ActionTooltip } from "@/components/action-tooltip";
import { CloudLine } from "@/components/cloud-line";
import { threadComputer } from "@/modules/computer/computer";
import { useComputerStatus } from "@/modules/computer/hooks/use-computer-status";
import { useProject } from "@/modules/projects/hooks/use-project";
import { useRuntimes } from "@/modules/runtimes/hooks/use-runtimes";
import { useRuntime } from "@/modules/runtimes/hooks/use-runtime";
import { isSandbox } from "@/modules/runtimes/sandbox";
import { githubIdentityNote } from "@/modules/threads/github-identity";
import { useShipReadiness } from "@/modules/threads/hooks/use-ship-readiness";
import { ContinueThreadDialog } from "@/modules/threads/components/continue-thread-dialog";
import type { Thread } from "@/modules/threads/types";

import { OverviewCard } from "./overview-card";
import { projectPlace } from "@/modules/projects/place";

export function EnvironmentCard({ thread, owned }: { thread: Thread; owned: boolean }) {
  const { project } = useProject(thread.projectId);
  const { runtime, loaded } = useRuntime(thread.runtimeId);
  const { runtimes } = useRuntimes();
  const cloud = runtimes.find((candidate) => candidate.isCloud);
  const sandbox = isSandbox(runtime) || (!runtime && Boolean(cloud));
  const name = runtime?.name ?? (sandbox ? cloud?.name : undefined);
  const { status } = useComputerStatus(threadComputer(thread.id));
  const { githubMode, runnerGithub } = useShipReadiness(thread.id, thread.running);
  const github = githubIdentityNote(runnerGithub, githubMode);
  const starting = sandbox && status?.available === true && status.state !== "awake";
  const computerLabel = name ?? (loaded ? "Runner revoked" : "…");
  const summary = project ? `${computerLabel} · ${project.name}` : computerLabel;

  return (
    <OverviewCard title="Environment" summary={summary}>
      <div className="flex flex-col">
        <Row
          icon={
            sandbox ? (
              <ActionTooltip label={starting ? "Starting" : "Cloud computer"} side="left">
                <span className="inline-flex">
                  <CloudLine aria-label={starting ? "Starting" : "Cloud computer"} />
                </span>
              </ActionTooltip>
            ) : (
              <ActionTooltip label={runtime?.online ? "Online" : "Offline"} side="left">
                <span className="inline-flex">
                  <IconDeviceDesktop aria-label={runtime?.online ? "Online" : "Offline"} />
                </span>
              </ActionTooltip>
            )
          }
          action={
            owned && thread.state !== "archived" ? <ContinueThreadDialog thread={thread} /> : null
          }
        >
          {name ?? (loaded ? "Runner revoked" : "…")}
          {starting && <span className="text-muted-foreground"> · starting</span>}
        </Row>
        {project && (
          <Row icon={<IconFolder />}>
            {project.name} <span className="text-muted-foreground">· {projectPlace(project)}</span>
          </Row>
        )}
        <Row icon={<IconGitBranch />}>{threadBranch(thread.id)}</Row>
        {github && (
          <Row icon={<GithubMark className="size-3!" />}>
            <ActionTooltip label={github.detail} side="left" className="max-w-64">
              <span tabIndex={0} className="cursor-default">
                {github.label}
              </span>
            </ActionTooltip>
          </Row>
        )}
      </div>
    </OverviewCard>
  );
}

function Row({
  icon,
  action,
  children,
}: {
  icon: ReactNode;
  action?: ReactNode;
  children: ReactNode;
}) {
  return (
    <p className="flex h-7 min-w-0 items-center gap-2 text-xs">
      <span className="flex size-4 shrink-0 items-center justify-center [&_svg]:size-3.5 [&_svg]:text-muted-foreground">
        {icon}
      </span>
      <span className="min-w-0 flex-1 truncate">{children}</span>
      {action}
    </p>
  );
}
