import { Link } from "@tanstack/react-router";
import { cn } from "cn";

import { useProject } from "../hooks/use-project";
import { useProjectPalettes } from "../hooks/use-project-palettes";
import { projectPlace } from "../place";
import { ProjectTile } from "./project-tile";

type Props = {
  projectId: string;
  className?: string;
};

export function ProjectBadge({ projectId, className }: Props) {
  const { project } = useProject(projectId);
  const palettes = useProjectPalettes();

  if (!project) return null;

  return (
    <Link
      to="/projects/$projectId"
      params={{ projectId }}
      title={projectPlace(project) || project.name}
      className={cn(
        "flex h-6 max-w-44 shrink-0 items-center gap-1.5 rounded-full border border-foreground/8 bg-muted/40 pr-2.5 pl-1 text-xs font-medium text-muted-foreground outline-none transition-colors hover:bg-muted hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50",
        className,
      )}
    >
      <ProjectTile
        projectId={projectId}
        palette={palettes.get(projectId)}
        decorative
        className="size-4 shrink-0"
      />
      <span className="truncate">{project.name}</span>
    </Link>
  );
}
