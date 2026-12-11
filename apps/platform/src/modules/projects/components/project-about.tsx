import { SectionCard } from "@aven/ui/section-card";
import { timeAgo } from "@/lib/format";

import type { Project } from "../types";
import { ProjectCompaction } from "./project-compaction";
import { ProjectDelete } from "./project-delete";
import { ProjectRunner } from "./project-runner";
import { ProjectSandboxSize } from "./project-sandbox-size";

const row = "flex items-center justify-between gap-4 px-4 py-2.5 text-sm";

export function ProjectAbout({ project }: { project: Project }) {
  return (
    <SectionCard title="About">
      <dl className="divide-y">
        <ProjectRunner project={project} className={row} />
        <ProjectSandboxSize project={project} className={row} />
        <ProjectCompaction project={project} className={row} />
        {project.defaultBranch && (
          <div className={row}>
            <dt className="text-muted-foreground">Default branch</dt>
            <dd className="font-mono text-xs">{project.defaultBranch}</dd>
          </div>
        )}
        <div className={row}>
          <dt className="text-muted-foreground">{project.directory ? "Added" : "Imported"}</dt>
          <dd>{timeAgo(project.createdAt, true)}</dd>
        </div>
      </dl>
      <ProjectDelete project={project} />
    </SectionCard>
  );
}
