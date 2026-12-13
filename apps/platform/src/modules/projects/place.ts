import type { Project } from "./types";

export const projectPlace = (project: Pick<Project, "repoFullName" | "directory">) =>
  project.repoFullName ?? project.directory ?? "";

export function repositoryDetail(label: string, fullName: string) {
  const slash = fullName.indexOf("/");

  if (slash === -1) return "";

  const owner = fullName.slice(0, slash);
  const repo = fullName.slice(slash + 1);

  if (repo.toLowerCase() === label.toLowerCase()) return owner;

  return fullName;
}

export function projectDetail(project: Pick<Project, "name" | "repoFullName" | "directory">) {
  if (project.repoFullName) return repositoryDetail(project.name, project.repoFullName);

  if (!project.directory) return "";

  const parts = project.directory.split("/").filter(Boolean);

  if (parts.length === 0) return "";

  const last = parts.at(-1);
  const parent = last?.toLowerCase() === project.name.toLowerCase() ? parts.slice(0, -1) : parts;

  if (parent.length === 0) return project.directory;

  return parent.slice(-2).join("/");
}
