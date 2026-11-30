import { formatMachineSizeSpecs } from "@aven/protocol/runtimes";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@aven/ui/select";
import { useCloudSizes } from "@/modules/platform/hooks/use-cloud-sizes";
import { useRuntimes } from "@/modules/runtimes/hooks/use-runtimes";

import { useCanManageProject } from "../hooks/use-can-manage-project";
import { useProjects } from "../hooks/use-projects";
import type { Project } from "../types";

const PLATFORM_DEFAULT = "__default__";

export function ProjectSandboxSize({
  project,
  className,
}: {
  project: Project;
  className: string;
}) {
  const canManage = useCanManageProject(project);
  const { runtimes } = useRuntimes();
  const { setSandboxSize } = useProjects();
  const hasCloud = runtimes.some((runtime) => runtime.isCloud);
  const shouldShow = project.directory === null && (hasCloud || project.sandboxSize !== null);
  const { catalog } = useCloudSizes(shouldShow);

  if (!shouldShow) return null;

  if (!catalog || catalog.sizes.length === 0) return null;

  const defaultSize =
    catalog.sizes.find((size) => size.id === catalog.defaultSizeId) ?? catalog.sizes[0]!;
  const selected = project.sandboxSize
    ? (catalog.sizes.find((size) => size.id === project.sandboxSize) ?? null)
    : null;
  const missingSelection = project.sandboxSize !== null && selected === null;

  if (!canManage) {
    const summary = selected
      ? `${selected.label} (${formatMachineSizeSpecs(selected)})`
      : `Platform default (${defaultSize.label} · ${formatMachineSizeSpecs(defaultSize)})`;
    return (
      <div className={className}>
        <dt className="text-muted-foreground">Cloud machine size</dt>
        <dd className="text-right text-xs text-foreground">{summary}</dd>
      </div>
    );
  }

  const options = [
    {
      value: PLATFORM_DEFAULT,
      label: `Platform default (${defaultSize.label} · ${formatMachineSizeSpecs(defaultSize)})`,
      disabled: false,
    },
    ...catalog.sizes.map((size) => ({
      value: size.id,
      label: `${size.label} (${formatMachineSizeSpecs(size)})`,
      disabled: false,
    })),
  ];

  if (missingSelection && project.sandboxSize) {
    options.unshift({
      value: project.sandboxSize,
      label: `${project.sandboxSize} (unavailable — using default)`,
      disabled: true,
    });
  }

  let currentValue = PLATFORM_DEFAULT;

  if (selected) currentValue = selected.id;
  else if (missingSelection && project.sandboxSize) currentValue = project.sandboxSize;

  return (
    <div className={className}>
      <dt className="flex min-w-0 flex-col">
        <span className="text-muted-foreground">Cloud machine size</span>
        <span className="text-xs text-muted-foreground/70">
          {missingSelection
            ? `Previously set to "${project.sandboxSize}", which is no longer offered; pick Platform default or another size.`
            : "New Aven Cloud threads in this project start with this size."}
        </span>
      </dt>
      <dd className="-mr-2.5">
        <Select
          items={options}
          value={currentValue}
          onValueChange={(next) => {
            if (!next || next === currentValue) return;

            void setSandboxSize(project, next === PLATFORM_DEFAULT ? null : next);
          }}
        >
          <SelectTrigger
            aria-label="Cloud machine size"
            className="border-transparent bg-transparent hover:bg-muted dark:border-transparent dark:bg-transparent dark:hover:bg-muted"
          >
            <SelectValue />
          </SelectTrigger>
          <SelectContent className="max-w-md">
            {options.map((option) => (
              <SelectItem key={option.value} value={option.value} disabled={option.disabled}>
                {option.label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      </dd>
    </div>
  );
}
