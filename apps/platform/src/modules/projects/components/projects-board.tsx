import {
  IconArrowRight,
  IconFolder,
  IconGitBranch,
  IconLoader2,
  IconPlus,
  IconRestore,
} from "@tabler/icons-react";
import { Link } from "@tanstack/react-router";
import { cn } from "cn";

import { ActionTooltip } from "@/components/action-tooltip";
import { GithubMark } from "@/components/brand-icons";
import { Badge } from "@aven/ui/badge";
import { Button, buttonVariants } from "@aven/ui/button";
import { shortTimeAgo } from "@/lib/format";
import { useRestoreThread } from "@/modules/threads/hooks/use-restore-thread";
import type { Thread } from "@/modules/threads/types";

import { projectDetail, projectPlace } from "../place";
import type { Project, ProjectActivity } from "../types";
import { ProjectTile } from "./project-tile";
import { RunnerStatus } from "./runner-status";

type Props = {
  entries: ProjectActivity[];
  palettes: Map<string, number>;
  limit?: number;
};

const SHOWN = 4;

function ProjectMeta({ project }: { project: Project }) {
  const PlaceIcon = project.repoFullName ? GithubMark : IconFolder;
  const source = projectDetail(project);

  return (
    <span className="flex min-w-0 items-center gap-2 text-xs text-muted-foreground/80">
      {source && (
        <span
          className="flex min-w-0 items-center gap-1"
          title={projectPlace(project) || project.name}
        >
          <PlaceIcon aria-hidden className="size-3 shrink-0 text-muted-foreground/70" />
          <span className="truncate">{source}</span>
        </span>
      )}
      {project.defaultBranch && (
        <span className="flex shrink-0 items-center gap-1 font-mono text-[11px] text-muted-foreground/70">
          <IconGitBranch aria-hidden className="size-3 shrink-0" />
          <span className="max-w-24 truncate">{project.defaultBranch}</span>
        </span>
      )}
      {project.runtimeId !== null && (
        <RunnerStatus
          runtimeId={project.runtimeId}
          className="max-w-32 shrink-0 gap-1 text-muted-foreground/75"
          iconClassName="flex shrink-0 items-center [&_svg]:size-3"
        />
      )}
    </span>
  );
}

function ActiveProjectCard({
  entry,
  palette,
  limit,
  onRestore,
}: {
  entry: ProjectActivity;
  palette: number | undefined;
  limit: number;
  onRestore: (thread: Thread) => void;
}) {
  const { project, threads, working } = entry;

  return (
    <li className="group/card flex flex-col overflow-hidden rounded-xl border border-border/70 bg-(--chrome) transition-[border-color,background-color] hover:border-foreground/15">
      <div className="flex items-center gap-2 px-3.5 py-3">
        <Link
          to="/projects/$projectId"
          params={{ projectId: project.id }}
          className="flex min-w-0 flex-1 items-center gap-3 rounded-lg outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
        >
          <ProjectTile
            projectId={project.id}
            palette={palette}
            working={working > 0}
            className="size-8 shrink-0"
          />
          <span className="flex min-w-0 flex-1 flex-col gap-0.5">
            <span className="flex min-w-0 items-center gap-2">
              <span className="truncate text-sm font-medium tracking-tight text-foreground">
                {project.name}
              </span>
              {working > 0 && (
                <span className="shrink-0 rounded-full bg-muted px-1.5 py-0.5 text-[11px] font-medium text-foreground tabular-nums">
                  {working} running
                </span>
              )}
            </span>
            <ProjectMeta project={project} />
          </span>
        </Link>
        <ActionTooltip label={`New thread in ${project.name}`}>
          <Link
            to="/threads"
            search={{ project: project.id }}
            aria-label={`New thread in ${project.name}`}
            className={cn(
              buttonVariants({ variant: "ghost", size: "icon-sm" }),
              "shrink-0 rounded-lg text-muted-foreground hover:bg-accent hover:text-foreground",
            )}
          >
            <IconPlus className="size-4" />
          </Link>
        </ActionTooltip>
      </div>
      <ul
        aria-label={`Threads in ${project.name}`}
        className="flex flex-col gap-0.5 border-t border-border/50 bg-background/35 p-1.5"
      >
        {threads.slice(0, limit).map((thread) => (
          <li key={thread.id} className="group/row flex items-center gap-1">
            <Link
              to="/threads/$threadId"
              params={{ threadId: thread.id }}
              className="flex h-8 min-w-0 flex-1 items-center gap-2.5 rounded-lg px-2.5 text-[13px] outline-none transition-colors hover:bg-accent/60 focus-visible:bg-accent/60 focus-visible:ring-2 focus-visible:ring-ring/50"
            >
              <span aria-hidden className="flex size-4 shrink-0 items-center justify-center">
                {thread.running ? (
                  <IconLoader2 className="size-3.5 text-foreground motion-safe:animate-spin" />
                ) : (
                  <span className="size-1.5 rounded-full bg-muted-foreground/40" />
                )}
              </span>
              <span className="min-w-0 flex-1 truncate text-foreground/90">{thread.title}</span>
              {thread.state !== "open" && (
                <Badge
                  variant="secondary"
                  className="h-4 border-0 px-1.5 text-[11px] font-normal capitalize"
                >
                  {thread.state}
                </Badge>
              )}
              <span className="shrink-0 font-mono text-[11px] text-muted-foreground/75 tabular-nums">
                {thread.running ? "working" : shortTimeAgo(thread.updatedAt)}
              </span>
            </Link>
            {thread.state === "archived" && (
              <ActionTooltip label="Restore thread">
                <Button
                  variant="ghost"
                  size="icon-xs"
                  aria-label={`Restore ${thread.title}`}
                  className="shrink-0 text-muted-foreground hover:text-foreground"
                  onClick={() => onRestore(thread)}
                >
                  <IconRestore className="size-3.5" />
                </Button>
              </ActionTooltip>
            )}
          </li>
        ))}
        {threads.length > limit && (
          <li>
            <Link
              to="/projects/$projectId"
              params={{ projectId: project.id }}
              className="flex h-7 items-center justify-between rounded-lg px-2.5 text-xs text-muted-foreground outline-none transition-colors hover:bg-accent/50 hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50"
            >
              <span className="tabular-nums">
                {threads.length - limit} more {threads.length - limit === 1 ? "thread" : "threads"}
              </span>
              <IconArrowRight aria-hidden className="size-3.5" />
            </Link>
          </li>
        )}
      </ul>
    </li>
  );
}

function IdleProjectCard({
  entry,
  palette,
}: {
  entry: ProjectActivity;
  palette: number | undefined;
}) {
  const { project } = entry;

  return (
    <li className="group/card flex items-center gap-2 rounded-xl border border-border/60 bg-card/60 px-3.5 py-3 transition-[border-color,background-color] hover:border-foreground/15 hover:bg-card">
      <Link
        to="/projects/$projectId"
        params={{ projectId: project.id }}
        className="flex min-w-0 flex-1 items-center gap-3 rounded-lg outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
      >
        <ProjectTile projectId={project.id} palette={palette} className="size-8 shrink-0" />
        <span className="flex min-w-0 flex-1 flex-col gap-0.5">
          <span className="truncate text-sm font-medium tracking-tight text-foreground">
            {project.name}
          </span>
          <ProjectMeta project={project} />
        </span>
      </Link>
      <ActionTooltip label={`New thread in ${project.name}`}>
        <Link
          to="/threads"
          search={{ project: project.id }}
          aria-label={`New thread in ${project.name}`}
          className={cn(
            buttonVariants({ variant: "ghost", size: "icon-sm" }),
            "shrink-0 rounded-lg text-muted-foreground/60 transition-colors hover:bg-accent hover:text-foreground group-hover/card:text-foreground",
          )}
        >
          <IconPlus className="size-4" />
        </Link>
      </ActionTooltip>
    </li>
  );
}

export function ProjectsBoard({ entries, palettes, limit = SHOWN }: Props) {
  const restore = useRestoreThread();
  const active = entries.filter((entry) => entry.threads.length > 0);
  const idle = entries.filter((entry) => entry.threads.length === 0);
  const split = active.length > 0 && idle.length > 0;

  return (
    <div className="min-h-0 flex-1 space-y-6 overflow-y-auto pb-4">
      {active.length > 0 && (
        <div className="space-y-2.5">
          {split && (
            <h2 className="flex items-center gap-2 px-0.5 text-[11px] font-medium tracking-wide text-muted-foreground uppercase">
              Active
              <span className="font-mono text-muted-foreground/60 tabular-nums">
                {active.length}
              </span>
            </h2>
          )}
          <ul
            aria-label={split ? "Active projects" : "Projects"}
            className="grid grid-cols-1 items-start gap-3 lg:grid-cols-2 2xl:grid-cols-3"
          >
            {active.map((entry) => (
              <ActiveProjectCard
                key={entry.project.id}
                entry={entry}
                palette={palettes.get(entry.project.id)}
                limit={limit}
                onRestore={(thread) => void restore(thread)}
              />
            ))}
          </ul>
        </div>
      )}
      {idle.length > 0 && (
        <div className="space-y-2.5">
          {split && (
            <h2 className="flex items-center gap-2 px-0.5 text-[11px] font-medium tracking-wide text-muted-foreground uppercase">
              Projects
              <span className="font-mono text-muted-foreground/60 tabular-nums">{idle.length}</span>
            </h2>
          )}
          <ul
            aria-label={split ? "Other projects" : "Projects"}
            className="grid grid-cols-1 gap-2.5 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4"
          >
            {idle.map((entry) => (
              <IdleProjectCard
                key={entry.project.id}
                entry={entry}
                palette={palettes.get(entry.project.id)}
              />
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}
