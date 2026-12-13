import { Link } from "@tanstack/react-router";
import { cn } from "cn";

import { ActionTooltip } from "@/components/action-tooltip";

import { useProject } from "../hooks/use-project";
import { projectPlace } from "../place";

type Props = {
  projectId: string;
  className?: string;
};

export function ProjectBadge({ projectId, className }: Props) {
  const { project } = useProject(projectId);

  if (!project) return null;

  return (
    <ActionTooltip label={projectPlace(project) || project.name} side="bottom">
      <Link
        to="/projects/$projectId"
        params={{ projectId }}
        className={cn(
          "flex h-6 max-w-44 shrink-0 items-center rounded-full border border-border/70 bg-card/40 px-2.5 text-xs font-medium text-muted-foreground outline-none transition-colors hover:bg-card hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring/50",
          className,
        )}
      >
        <span className="truncate">{project.name}</span>
      </Link>
    </ActionTooltip>
  );
}
