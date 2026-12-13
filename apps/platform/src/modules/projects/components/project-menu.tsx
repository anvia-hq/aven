import { IconFolder, IconGitBranch, IconSearch, IconX } from "@tabler/icons-react";
import { useState } from "react";

import { Button } from "@aven/ui/button";
import { Input } from "@aven/ui/input";
import { Popover, PopoverContent, PopoverTrigger } from "@aven/ui/popover";
import type { Runtime } from "@/modules/runtimes/types";
import type { Thread } from "@/modules/threads/types";

import { projectPlace } from "../place";
import { projectFits } from "../project-fits";
import { recentProjects } from "../recent-projects";
import type { GithubRepository, Project } from "../types";
import { AddProjectDialog } from "./add-project-dialog";
import { ProjectMenuFolders } from "./project-menu-folders";
import { matchesProjectQuery, ProjectRows } from "./project-menu-parts";
import { ProjectMenuRepositories } from "./project-menu-repositories";

type Props = {
  runtime: Runtime | undefined;
  projects: Project[];
  threads: Thread[];
  value: string | undefined;
  adding: boolean;
  onPick: (projectId: string) => void;
  onAddFolder: (path: string) => void;
  onAddRepository: (installationId: string, repository: GithubRepository) => void;
};

const PLACEHOLDER = "Add a project";

export function ProjectMenu({
  runtime,
  projects,
  threads,
  value,
  adding,
  onPick,
  onAddFolder,
  onAddRepository,
}: Props) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [creating, setCreating] = useState(false);
  const sandbox = runtime?.isCloud === true;
  const chosen = projects.find((project) => project.id === value);
  const recent = recentProjects(projects, threads).filter(
    (project) =>
      projectFits(project, runtime) &&
      matchesProjectQuery(query, project.name, projectPlace(project)),
  );

  function choose(projectId: string) {
    setOpen(false);
    onPick(projectId);
  }

  return (
    <>
      <Popover
        open={open}
        onOpenChange={(next) => {
          setOpen(next);

          if (!next) setQuery("");
        }}
      >
        <PopoverTrigger
          render={
            <Button
              variant="outline"
              size="sm"
              aria-label="Project"
              aria-expanded={open}
              className="border-transparent bg-muted/40 dark:border-transparent dark:bg-muted/40 max-w-48 min-w-0 rounded-full px-3 text-muted-foreground"
            />
          }
        >
          {sandbox ? <IconGitBranch /> : <IconFolder />}
          <span className="truncate">{chosen?.name ?? PLACEHOLDER}</span>
        </PopoverTrigger>
        <PopoverContent
          align="start"
          className="w-80 gap-0 overflow-hidden rounded-xl p-0 shadow-lg"
        >
          <div className="flex h-10 shrink-0 items-center gap-2 border-b border-border/60 px-3">
            <IconSearch className="size-4 shrink-0 text-muted-foreground/70" />
            <Input
              aria-label={sandbox ? "Search repositories" : "Search folders"}
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              placeholder={sandbox ? "Search repositories" : "Search folders"}
              className="h-full flex-1 rounded-none border-0 bg-transparent px-0 text-sm shadow-none placeholder:text-muted-foreground/60 focus-visible:border-transparent focus-visible:ring-0! dark:bg-transparent"
              autoFocus
            />
            {query.length > 0 && (
              <Button
                type="button"
                variant="ghost"
                size="icon-xs"
                aria-label="Clear search"
                className="size-5 shrink-0 rounded-full text-muted-foreground hover:text-foreground"
                onClick={() => setQuery("")}
              >
                <IconX className="size-3.5" />
              </Button>
            )}
          </div>
          {sandbox ? (
            <ProjectMenuRepositories
              query={query}
              projects={projects}
              recent={recent}
              value={value}
              adding={adding}
              onPick={choose}
              onNew={() => {
                setOpen(false);
                setCreating(true);
              }}
              onAdd={(installationId, repository) => {
                setOpen(false);
                onAddRepository(installationId, repository);
              }}
            />
          ) : (
            <div className="max-h-72 min-h-0 flex-1 scroll-py-1.5 overflow-x-hidden overflow-y-auto p-1.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
              <ProjectRows label="Recent" projects={recent} value={value} onPick={choose} />
              <ProjectMenuFolders
                runtime={runtime}
                query={query}
                projects={projects}
                adding={adding}
                onPick={choose}
                onAdd={(path) => {
                  setOpen(false);
                  onAddFolder(path);
                }}
              />
              <ProjectRows
                label="Repositories"
                projects={projects.filter(
                  (project) =>
                    project.repoFullName !== null &&
                    !recent.some((shown) => shown.id === project.id) &&
                    matchesProjectQuery(query, project.name, projectPlace(project)),
                )}
                value={value}
                onPick={choose}
              />
            </div>
          )}
        </PopoverContent>
      </Popover>
      {creating && (
        <AddProjectDialog
          open={creating}
          onOpenChange={setCreating}
          onAdded={(project) => onPick(project.id)}
        />
      )}
    </>
  );
}
