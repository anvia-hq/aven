import { IconPlus } from "@tabler/icons-react";

import { Button } from "@aven/ui/button";
import { GithubMark } from "@/components/brand-icons";

import { useGithubRepositories } from "../hooks/use-github-repositories";
import { projectDetail, projectPlace, repositoryDetail } from "../place";
import type { GithubRepository, Project } from "../types";
import {
  matchesProjectQuery,
  MenuGroup,
  MenuNote,
  MenuRow,
  MenuSkeleton,
  ProjectRows,
} from "./project-menu-parts";

type Props = {
  query: string;
  projects: Project[];
  recent: Project[];
  value: string | undefined;
  adding: boolean;
  onPick: (projectId: string) => void;
  onNew: () => void;
  onAdd: (installationId: string, repository: GithubRepository) => void;
};

function NewRepositoryFooter({ adding, onNew }: { adding: boolean; onNew: () => void }) {
  return (
    <div className="shrink-0 border-t border-border/60 p-1.5">
      <MenuRow
        icon={<IconPlus className="size-4" />}
        label="New repository"
        disabled={adding}
        onClick={onNew}
      />
    </div>
  );
}

function GithubNote({
  configured,
  installUrl,
}: {
  configured: boolean;
  installUrl: string | null;
}) {
  if (!configured) return <MenuNote>GitHub is not set up on this control plane yet.</MenuNote>;

  return (
    <MenuNote>
      {installUrl ? (
        <a href={installUrl} className="text-foreground underline underline-offset-2">
          Install the Aven app on GitHub
        </a>
      ) : (
        "Install the Aven app on GitHub"
      )}{" "}
      to add a repository.
    </MenuNote>
  );
}

export function ProjectMenuRepositories({
  query,
  projects,
  recent,
  value,
  adding,
  onPick,
  onNew,
  onAdd,
}: Props) {
  const github = useGithubRepositories(true);
  const recentIds = new Set(recent.map((project) => project.id));
  const recentRepos = new Set(
    recent.flatMap((project) => (project.repoFullName ? [project.repoFullName.toLowerCase()] : [])),
  );
  const listed = github.repositories.filter(
    (repository) =>
      !recentRepos.has(repository.fullName.toLowerCase()) &&
      matchesProjectQuery(query, repository.fullName),
  );
  const projectOf = (fullName: string) =>
    projects.find((project) => project.repoFullName?.toLowerCase() === fullName.toLowerCase());

  const browsing = github.loaded && github.configured && github.installations.length > 0;
  const waiting = !github.loaded || (github.installation !== "" && !github.repositoriesLoaded);
  const shown = projects.filter(
    (project) =>
      project.repoFullName !== null &&
      !recentIds.has(project.id) &&
      matchesProjectQuery(query, project.name, projectPlace(project)) &&
      !listed.some(
        (repository) => repository.fullName.toLowerCase() === project.repoFullName?.toLowerCase(),
      ),
  );
  const hasRepositories = shown.length > 0 || listed.length > 0;
  const showRepositoryGroup =
    hasRepositories ||
    (browsing &&
      (github.installations.length > 1 ||
        Boolean(github.repositoriesError) ||
        recent.length === 0));

  function renderRepositories() {
    if (waiting && !hasRepositories) return <MenuSkeleton />;

    if (!browsing && !hasRepositories) {
      if (recent.length > 0) return null;

      return <GithubNote configured={github.configured} installUrl={github.installUrl} />;
    }

    if (!showRepositoryGroup) return null;

    return (
      <MenuGroup label="Repositories">
        {browsing && github.installations.length > 1 && (
          <div className="flex gap-1 overflow-x-auto px-1.5 pb-1.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
            {github.installations.map((installation) => (
              <Button
                key={installation.id}
                type="button"
                size="xs"
                variant={installation.id === github.installation ? "secondary" : "ghost"}
                className="shrink-0 rounded-md px-2 text-xs"
                onClick={() => github.chooseInstallation(installation.id)}
              >
                {installation.accountLogin}
              </Button>
            ))}
          </div>
        )}
        {github.repositoriesError && <MenuNote>{github.repositoriesError}</MenuNote>}
        {shown.map((project) => (
          <MenuRow
            key={project.id}
            pressed={project.id === value}
            icon={<GithubMark className="size-4" />}
            label={project.name}
            detail={projectDetail(project)}
            onClick={() => onPick(project.id)}
          />
        ))}
        {browsing &&
          listed.map((repository) => {
            const project = projectOf(repository.fullName);
            const name = repository.fullName.split("/")[1] ?? repository.fullName;
            return (
              <MenuRow
                key={repository.fullName}
                pressed={project?.id === value}
                icon={<GithubMark className="size-4" />}
                label={name}
                detail={repositoryDetail(name, repository.fullName)}
                disabled={adding && !project}
                onClick={() =>
                  project ? onPick(project.id) : onAdd(github.installation, repository)
                }
              />
            );
          })}
        {!hasRepositories && !github.repositoriesError && (
          <MenuNote>No repositories match.</MenuNote>
        )}
      </MenuGroup>
    );
  }

  return (
    <>
      <div className="max-h-72 min-h-0 flex-1 scroll-py-1.5 overflow-x-hidden overflow-y-auto p-1.5 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
        <ProjectRows label="Recent" projects={recent} value={value} onPick={onPick} />
        {renderRepositories()}
      </div>
      {github.configured && <NewRepositoryFooter adding={adding} onNew={onNew} />}
    </>
  );
}
