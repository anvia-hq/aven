import {
  IconChevronsDown,
  IconChevronsUp,
  IconColumns2,
  IconGitBranch,
  IconGitCompare,
  IconRefresh,
} from "@tabler/icons-react";
import { cn } from "cn";
import { useEffect, useMemo, useRef, useState } from "react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Button } from "@aven/ui/button";
import { PanelNotice } from "@aven/ui/panel-notice";
import { SidePanel } from "@aven/ui/side-panel";
import { Tabs, TabsList, TabsTrigger } from "@aven/ui/tabs";

import { useDiffPreferences } from "../hooks/use-diff-preferences";
import { useThreadDiff } from "../hooks/use-thread-diff";
import { isDiffLayout, isDiffScope, type DiffFile, type DiffScope } from "../types";
import { flatten, startsOpen } from "../flatten";
import { DiffFilePicker } from "./diff-file-picker";
import { DiffVirtualList } from "./diff-virtual-list";

type Props = {
  threadId: string;
  running: boolean;
  onClose: () => void;
};

const EMPTY: Record<DiffScope, string> = {
  turn: "The last turn changed no files.",
  unshipped: "Everything the branch changed is shipped.",
  all: "This thread has not changed any files yet.",
};

export function DiffPanel({ threadId, running, onClose }: Props) {
  const { scope, setScope, layout, setLayout } = useDiffPreferences();
  const {
    loaded,
    problem,
    refreshing,
    available,
    truncated,
    branch,
    files,
    additions,
    deletions,
    refresh,
  } = useThreadDiff(threadId, scope, running);
  const [opened, setOpened] = useState<Record<string, boolean>>({});
  const [scrollTo, setScrollTo] = useState<{ path: string; seq: number } | null>(null);
  const previousRef = useRef<{ threadId: string; files: DiffFile[] }>({ threadId, files: [] });

  if (previousRef.current.threadId !== threadId) {
    previousRef.current = { threadId, files: [] };
  }

  if (loaded) {
    previousRef.current = { threadId, files };
  }

  const switchingScope = !loaded && previousRef.current.files.length > 0;
  const shownFiles = switchingScope ? previousRef.current.files : files;

  useEffect(() => {
    setOpened({});
    setScrollTo(null);
  }, [threadId]);

  const items = useMemo(() => flatten(shownFiles, layout, opened), [shownFiles, layout, opened]);
  const anyOpen = useMemo(
    () => shownFiles.some((file) => opened[file.path] ?? startsOpen(file)),
    [shownFiles, opened],
  );

  const toggleAll = () => {
    const next: Record<string, boolean> = {};
    for (const file of shownFiles) next[file.path] = !anyOpen;
    setOpened(next);
  };

  const jumpToFile = (path: string) => {
    setOpened((now) => (now[path] === true ? now : { ...now, [path]: true }));
    setScrollTo((prev) => ({ path, seq: (prev?.seq ?? 0) + 1 }));
  };

  return (
    <SidePanel
      title="Changes"
      icon={IconGitCompare}
      onClose={onClose}
      actions={
        <>
          <div className="min-w-0 flex-1">
            {files.length > 0 && (
              <DiffFilePicker
                files={files}
                additions={additions}
                deletions={deletions}
                onSelect={jumpToFile}
              />
            )}
          </div>
          {files.length > 0 && (
            <ActionTooltip label={anyOpen ? "Collapse all files" : "Expand all files"}>
              <Button
                variant="ghost"
                size="icon-sm"
                aria-label={anyOpen ? "Collapse all files" : "Expand all files"}
                onClick={toggleAll}
              >
                {anyOpen ? <IconChevronsUp /> : <IconChevronsDown />}
              </Button>
            </ActionTooltip>
          )}
          <ActionTooltip label="Refresh changes">
            <Button variant="ghost" size="icon-sm" aria-label="Refresh changes" onClick={refresh}>
              <IconRefresh className={cn(refreshing && "animate-spin")} />
            </Button>
          </ActionTooltip>
          <Tabs value={layout} onValueChange={(next) => isDiffLayout(next) && setLayout(next)}>
            <TabsList aria-label="Layout">
              <ActionTooltip label="Unified diff">
                <TabsTrigger value="unified" aria-label="Unified">
                  <IconColumns2 className="rotate-90" />
                </TabsTrigger>
              </ActionTooltip>
              <ActionTooltip label="Split diff">
                <TabsTrigger value="split" aria-label="Split">
                  <IconColumns2 />
                </TabsTrigger>
              </ActionTooltip>
            </TabsList>
          </Tabs>
        </>
      }
    >
      <div className="flex shrink-0 items-center justify-between gap-2 border-b px-4 py-2">
        <Tabs value={scope} onValueChange={(next) => isDiffScope(next) && setScope(next)}>
          <TabsList aria-label="Diff scope" className="h-7 p-0.5">
            <ActionTooltip label="Changes from the latest agent turn">
              <TabsTrigger value="turn" className="h-6 px-2 text-xs">
                Last turn
              </TabsTrigger>
            </ActionTooltip>
            <ActionTooltip label="Changes since the last push or PR">
              <TabsTrigger value="unshipped" className="h-6 px-2 text-xs">
                Unshipped
              </TabsTrigger>
            </ActionTooltip>
            <ActionTooltip label="All changes on this thread's branch">
              <TabsTrigger value="all" className="h-6 px-2 text-xs">
                Full diff
              </TabsTrigger>
            </ActionTooltip>
          </TabsList>
        </Tabs>
        {branch && (
          <span
            className="flex min-w-0 items-center gap-1 truncate font-mono text-xs text-muted-foreground"
            title={branch}
          >
            <IconGitBranch className="size-3.5 shrink-0" />
            <span className="truncate">{branch}</span>
          </span>
        )}
      </div>
      {shownFiles.length > 0 ? (
        <div
          className={cn(
            "flex min-h-0 flex-1 flex-col transition-opacity duration-150",
            switchingScope && "opacity-60",
          )}
        >
          <DiffVirtualList
            items={items}
            scrollTo={scrollTo}
            onToggle={(file, open) => setOpened((now) => ({ ...now, [file.path]: open }))}
            footer={
              truncated
                ? "The diff is too large to show in full; the end of it is left out."
                : undefined
            }
          />
        </div>
      ) : (
        <div className="min-h-0 flex-1 overflow-y-auto">
          {!loaded && <PanelNotice>Loading changes…</PanelNotice>}
          {problem && <PanelNotice>{problem}</PanelNotice>}
          {loaded && !problem && available === false && (
            <PanelNotice>
              This thread has no workspace yet. It is made when the agent first works on the thread.
            </PanelNotice>
          )}
          {loaded && available && <PanelNotice>{EMPTY[scope]}</PanelNotice>}
        </div>
      )}
    </SidePanel>
  );
}
