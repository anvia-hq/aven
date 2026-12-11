import { useAtom } from "jotai";
import { useEffect, useRef } from "react";

import type { CompactionMode } from "@aven/protocol/types";
import { toast } from "@aven/ui/toast";
import { attempt, postJson } from "@/lib/api";
import { createListStore } from "@/lib/list-store";

import { projectsAtom } from "../atoms/projects-atom";
import type { Project } from "../types";

const projectsStore = createListStore<Project>({
  path: "/projects",
  atom: projectsAtom,
  label: "projects",
});

export const resetProjects = projectsStore.reset;

export function useProjects() {
  const [projects, setProjects] = useAtom(projectsAtom);
  const compactionQueue = useRef<Promise<unknown>>(Promise.resolve());

  useEffect(() => {
    if (projects === null) void projectsStore.refresh();
  }, [projects]);

  async function addFolder(input: { runtimeId: string; path: string; name?: string }) {
    const project = await attempt("Could not add the folder", () =>
      postJson<Project>("/projects/folder", input),
    );

    if (!project) return null;

    setProjects((current) => (current ? [project, ...current] : [project]));
    toast.add({ title: "Folder added", description: project.name, type: "success" });
    return project;
  }

  async function addRepository(input: { runtimeId: string; repository: string; name?: string }) {
    const project = await attempt("Could not add the repository", () =>
      postJson<Project>("/projects/repository", input),
    );

    if (!project) return null;

    setProjects((current) => (current ? [project, ...current] : [project]));
    toast.add({ title: "Repository added", description: project.name, type: "success" });
    return project;
  }

  async function addGithubRepository(input: {
    installationId: string;
    repository: string;
    name?: string;
  }) {
    const project = await attempt("Could not add the repository", () =>
      postJson<Project>("/projects/github", input),
    );

    if (!project) return null;

    setProjects((current) => (current ? [project, ...current] : [project]));
    toast.add({ title: "Repository added", description: project.name, type: "success" });
    return project;
  }

  async function addNewGithubRepository(input: {
    installationId: string;
    name: string;
    private: boolean;
  }) {
    const project = await attempt("Could not create the repository", () =>
      postJson<Project>("/projects/github/new", input),
    );

    if (!project) return null;

    setProjects((current) => (current ? [project, ...current] : [project]));
    toast.add({ title: "Repository created", description: project.name, type: "success" });
    return project;
  }

  async function moveProject(project: Project, runtimeId: string) {
    const moved = await attempt("Could not change the runner", () =>
      postJson<Project>(`/projects/${project.id}`, { runtimeId }, "PATCH"),
    );

    if (!moved) return null;

    setProjects(
      (current) => current?.map((entry) => (entry.id === moved.id ? moved : entry)) ?? null,
    );
    toast.add({
      title: "Runner changed",
      description: `New threads in ${project.name} run on the new runner.`,
      type: "success",
    });
    return moved;
  }

  async function setSandboxSize(project: Project, sandboxSize: string | null) {
    const updated = await attempt("Could not change the machine size", () =>
      postJson<Project>(`/projects/${project.id}`, { sandboxSize }, "PATCH"),
    );

    if (!updated) return null;

    setProjects(
      (current) => current?.map((entry) => (entry.id === updated.id ? updated : entry)) ?? null,
    );
    toast.add({
      title: "Machine size updated",
      description:
        sandboxSize === null
          ? `New Aven Cloud threads in ${project.name} will use the platform default.`
          : `New Aven Cloud threads in ${project.name} will use this machine size.`,
      type: "success",
    });
    return updated;
  }

  async function setCompaction(
    project: Project,
    compactionMode: CompactionMode | null,
    compactionAfterTokens: number | null,
  ) {
    const request = compactionQueue.current.then(() =>
      attempt("Could not update compaction setting", () =>
        postJson<Project>(
          `/projects/${project.id}`,
          { compactionMode, compactionAfterTokens },
          "PATCH",
        ),
      ),
    );

    compactionQueue.current = request;
    const updated = await request;

    if (!updated) return null;

    setProjects(
      (current) => current?.map((entry) => (entry.id === updated.id ? updated : entry)) ?? null,
    );
    let description = `Threads in ${project.name} will follow your personal compaction setting.`;

    if (compactionMode === "auto") {
      description = `Threads in ${project.name} will compact automatically at 70% of context.`;
    } else if (compactionMode === "disabled") {
      description = `Automatic compaction is disabled for threads in ${project.name}.`;
    } else if (compactionMode === "custom" && compactionAfterTokens !== null) {
      description = `Threads in ${project.name} will compact after ${compactionAfterTokens.toLocaleString()} tokens.`;
    }

    toast.add({ title: "Compaction setting updated", description, type: "success" });
    return updated;
  }

  return {
    projects: projects ?? [],
    loaded: projects !== null,
    refresh: projectsStore.refresh,
    addFolder,
    addRepository,
    addGithubRepository,
    addNewGithubRepository,
    moveProject,
    setSandboxSize,
    setCompaction,
  };
}
