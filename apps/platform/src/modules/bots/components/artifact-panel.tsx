import { IconDownload, IconFile, IconX } from "@tabler/icons-react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Button } from "@aven/ui/button";
import { NativeSelect } from "@aven/ui/native-select";

import { artifactSource, downloadName } from "../artifacts";
import type { ArtifactFile, ArtifactGroup } from "../types";
import { ArtifactBody } from "./artifact-body";

export function ArtifactPanel({
  botId,
  group,
  version,
  number,
  onVersion,
  onClose,
}: {
  botId: string;
  group: ArtifactGroup;
  version: ArtifactFile;
  number: number;
  onVersion: (name: string) => void;
  onClose: () => void;
}) {
  const total = group.versions.length;

  return (
    <section
      aria-label={group.title}
      data-role="artifact-panel"
      className="flex size-full min-w-0 flex-col overflow-hidden bg-background"
    >
      <header className="flex h-11 shrink-0 items-center gap-2 border-b px-3">
        <IconFile className="size-4 shrink-0 text-muted-foreground" />
        <h2 className="min-w-0 flex-1 truncate text-sm font-medium">{group.title}</h2>
        {total > 1 && (
          <NativeSelect
            size="sm"
            aria-label="Version"
            value={version.name}
            onChange={(event) => onVersion(event.target.value)}
          >
            {group.versions.map((each, index) => (
              <option key={each.name} value={each.name}>
                {`Version ${total - index}${index === 0 ? " (latest)" : ""}`}
              </option>
            ))}
          </NativeSelect>
        )}
        <ActionTooltip label={`Download ${group.title}${total > 1 ? ` v${number}` : ""}`}>
          <Button
            variant="ghost"
            size="icon-sm"
            aria-label={`Download ${group.title}${total > 1 ? ` version ${number}` : ""}`}
            nativeButton={false}
            render={
              <a href={artifactSource(botId, version.name)} download={downloadName(version)} />
            }
          >
            <IconDownload />
          </Button>
        </ActionTooltip>
        <ActionTooltip label="Close file">
          <Button variant="ghost" size="icon-sm" aria-label="Close file" onClick={onClose}>
            <IconX />
          </Button>
        </ActionTooltip>
      </header>
      <div className="min-h-0 flex-1">
        <ArtifactBody botId={botId} artifact={version} />
      </div>
    </section>
  );
}
