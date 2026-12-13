import { IconCheck, IconFolder } from "@tabler/icons-react";
import { cn } from "cn";
import type { ReactNode } from "react";

import { Button } from "@aven/ui/button";
import { Skeleton } from "@aven/ui/skeleton";
import { GithubMark } from "@/components/brand-icons";

import { projectDetail } from "../place";
import type { Project } from "../types";

export const matchesProjectQuery = (query: string, ...parts: string[]) =>
  parts.join(" ").toLowerCase().includes(query.trim().toLowerCase());

export function ProjectRows({
  label,
  projects,
  value,
  onPick,
}: {
  label: string;
  projects: Project[];
  value: string | undefined;
  onPick: (projectId: string) => void;
}) {
  if (projects.length === 0) return null;

  return (
    <MenuGroup label={label}>
      {projects.map((project) => (
        <MenuRow
          key={project.id}
          pressed={project.id === value}
          icon={project.repoFullName ? <GithubMark className="size-4" /> : <IconFolder />}
          label={project.name}
          detail={projectDetail(project)}
          onClick={() => onPick(project.id)}
        />
      ))}
    </MenuGroup>
  );
}

export function MenuNote({ children }: { children: ReactNode }) {
  return <p className="px-2.5 py-4 text-center text-xs text-muted-foreground">{children}</p>;
}

export function MenuGroup({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="-mx-1.5 mt-1.5 flex flex-col gap-0.5 border-t border-border/60 px-1.5 pt-1.5 first:mt-0 first:border-t-0 first:pt-0">
      <p className="px-2.5 pt-1 pb-1.5 text-[11px] font-medium tracking-wide text-muted-foreground/75 uppercase">
        {label}
      </p>
      {children}
    </div>
  );
}

export function MenuRow({
  icon,
  label,
  detail,
  pressed,
  disabled,
  onClick,
}: {
  icon: ReactNode;
  label: string;
  detail?: string;
  pressed?: boolean;
  disabled?: boolean;
  onClick: () => void;
}) {
  return (
    <Button
      type="button"
      variant="ghost"
      aria-pressed={pressed}
      disabled={disabled}
      className="h-8.5 w-full justify-start gap-2.5 rounded-lg px-2.5 font-normal text-foreground/90 hover:bg-accent/70! aria-pressed:bg-accent/80 aria-pressed:font-medium aria-pressed:text-foreground"
      onClick={onClick}
    >
      <span
        className={cn(
          "flex size-4 shrink-0 items-center justify-center text-muted-foreground/75 [&_svg]:size-4",
          pressed && "text-foreground",
        )}
      >
        {icon}
      </span>
      <span className="min-w-0 flex-1 truncate text-left text-sm">{label}</span>
      {detail && (
        <span className="max-w-28 shrink-0 truncate text-xs font-normal text-muted-foreground/70">
          {detail}
        </span>
      )}
      {pressed && <IconCheck className="size-3.5 shrink-0 text-foreground" />}
    </Button>
  );
}

export function MenuSkeleton() {
  return (
    <div className="flex flex-col gap-1 py-1" aria-busy="true">
      {["w-28", "w-36", "w-24", "w-32"].map((width) => (
        <div key={width} className="flex h-8.5 items-center gap-2.5 px-2.5">
          <Skeleton className="size-4 shrink-0 rounded-full" />
          <Skeleton className={cn("h-3.5", width)} />
          <Skeleton className="ml-auto h-3 w-12" />
        </div>
      ))}
    </div>
  );
}
