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

import { GithubMark } from "@/components/brand-icons";
import { Badge } from "@aven/ui/badge";
import { Button, buttonVariants } from "@aven/ui/button";
import { shortTimeAgo } from "@/lib/format";
import { useRestoreThread } from "@/modules/threads/hooks/use-restore-thread";

import { projectPlace, projectPlaceShort } from "../place";
import type { ProjectActivity } from "../types";
import { ProjectTile } from "./project-tile";
import { RunnerStatus } from "./runner-status";

type Props = {
  entries: ProjectActivity[];
  palettes: Map<string, number>;
  limit?: number;
};

const SHOWN = 4;

export function ProjectsBoard({ entries, palettes, limit = SHOWN }: Props) {
  const restore = useRestoreThread();

  return (
    <div className="min-h-0 flex-1 overflow-y-auto">
      <ul
        aria-label="Projects"
        className="grid grid-cols-1 gap-4 lg:grid-cols-2 2xl:grid-cols-3 min-[120rem]:grid-cols-4"
      >
        {entries.map(({ project, threads, working }) => {
          const PlaceIcon = project.repoFullName ? GithubMark : IconFolder;

          return (
            <li
              key={project.id}
              className="group/card flex min-h-56 flex-col overflow-hidden rounded-xl border border-foreground/8 bg-card transition-colors hover:border-foreground/15"
            >
              <div className="flex items-start gap-1 p-1.5">
                <Link
                  to="/projects/$projectId"
                  params={{ projectId: project.id }}
                  className="flex min-w-0 flex-1 items-center gap-3 rounded-lg p-2 outline-none focus-visible:ring-2 focus-visible:ring-ring/50"
                >
                  <ProjectTile
                    projectId={project.id}
                    palette={palettes.get(project.id)}
                    working={working > 0}
                    className="size-9"
                  />
                  <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                    <span className="truncate font-medium leading-tight">{project.name}</span>
                    <span
                      className="flex min-w-0 items-center gap-1 text-xs text-muted-foreground"
                      title={projectPlace(project)}
                    >
                      <PlaceIcon aria-hidden className="size-3.5 shrink-0" />
                      <span className="truncate">{projectPlaceShort(project)}</span>
                    </span>
                  </span>
                </Link>
                <Link
                  to="/threads"
                  search={{ project: project.id }}
                  aria-label={`New thread in ${project.name}`}
                  className={cn(
                    buttonVariants({ variant: "ghost", size: "icon-sm" }),
                    "mt-2 mr-1 text-muted-foreground",
                  )}
                >
                  <IconPlus />
                </Link>
              </div>
              {threads.length === 0 ? (
                <div className="flex flex-1 flex-col items-center justify-center gap-1.5 px-4 pb-4 text-center">
                  <p className="text-sm text-muted-foreground">No threads yet</p>
                  <Link
                    to="/threads"
                    search={{ project: project.id }}
                    className="rounded-md text-xs font-medium text-foreground/80 underline-offset-4 outline-none hover:text-foreground hover:underline focus-visible:ring-2 focus-visible:ring-ring/50"
                  >
                    Start a thread
                  </Link>
                </div>
              ) : (
                <ul
                  aria-label={`Threads in ${project.name}`}
                  className="flex flex-1 flex-col px-1.5 pb-1.5"
                >
                  {threads.slice(0, limit).map((thread) => (
                    <li key={thread.id} className="group/row flex items-center gap-1">
                      <Link
                        to="/threads/$threadId"
                        params={{ threadId: thread.id }}
                        className="flex min-w-0 flex-1 items-center gap-3 rounded-lg py-1.5 pr-2.5 pl-2 text-sm outline-none transition-colors hover:bg-muted/60 focus-visible:bg-muted/60 focus-visible:ring-2 focus-visible:ring-ring/50"
                      >
                        <span aria-hidden className="flex w-9 shrink-0 justify-center">
                          {thread.running ? (
                            <IconLoader2 className="size-3.5 text-muted-foreground motion-safe:animate-spin" />
                          ) : (
                            <span className="size-1.5 rounded-full bg-muted-foreground/35" />
                          )}
                        </span>
                        <span className="min-w-0 flex-1 truncate">{thread.title}</span>
                        {thread.state !== "open" && (
                          <Badge variant="secondary" className="h-4 px-1.5 text-[11px] capitalize">
                            {thread.state}
                          </Badge>
                        )}
                        <span className="shrink-0 text-[11px] text-muted-foreground tabular-nums">
                          {thread.running ? "working" : shortTimeAgo(thread.updatedAt)}
                        </span>
                      </Link>
                      {thread.state === "archived" && (
                        <Button
                          variant="ghost"
                          size="icon-sm"
                          aria-label={`Restore ${thread.title}`}
                          title="Restore"
                          className="shrink-0 text-muted-foreground hover:text-foreground"
                          onClick={() => void restore(thread)}
                        >
                          <IconRestore />
                        </Button>
                      )}
                    </li>
                  ))}
                </ul>
              )}
              <div className="flex min-h-9 items-center gap-3 border-t border-foreground/6 py-2 pr-4 pl-3.5 text-xs text-muted-foreground">
                <RunnerStatus
                  runtimeId={project.runtimeId}
                  className="max-w-48 shrink-0"
                  iconClassName="mr-3 flex w-9 shrink-0 justify-center"
                />
                {project.defaultBranch && (
                  <span className="flex min-w-0 items-center gap-1">
                    <IconGitBranch aria-hidden className="size-3.5 shrink-0" />
                    <span className="truncate font-mono">{project.defaultBranch}</span>
                  </span>
                )}
                {threads.length > limit && (
                  <Link
                    to="/projects/$projectId"
                    params={{ projectId: project.id }}
                    className="ml-auto flex shrink-0 items-center gap-1 rounded-md outline-none hover:text-foreground focus-visible:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50"
                  >
                    {threads.length - limit} more
                    <IconArrowRight aria-hidden className="size-3" />
                  </Link>
                )}
              </div>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
