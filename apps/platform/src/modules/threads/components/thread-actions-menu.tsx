import { IconArchive, IconPin, IconRestore } from "@tabler/icons-react";

import { DropdownMenuItem } from "@aven/ui/dropdown-menu";
import { SidebarMenuAction } from "@aven/ui/sidebar";

import type { Thread } from "../types";
import { ThreadOptionsMenu } from "./thread-options-menu";

type Props = {
  thread: Thread;
  onTogglePin?: () => void;
  onArchive?: () => void;
  onRestore?: () => void;
  onShare: () => void;
  onRename: () => void;
};

export function ThreadActionsMenu({
  thread,
  onTogglePin,
  onArchive,
  onRestore,
  onShare,
  onRename,
}: Props) {
  return (
    <ThreadOptionsMenu
      thread={thread}
      canRun={!onRestore}
      canColor
      canTitle
      onShare={onShare}
      onRename={onRename}
      trigger={
        <SidebarMenuAction
          className="right-2 group-has-focus-visible/menu-item:opacity-100 group-hover/menu-item:opacity-100 peer-data-active/menu-button:text-sidebar-accent-foreground data-popup-open:opacity-100 md:opacity-0"
          aria-label={`Options for ${thread.title}`}
          title="More"
        />
      }
      leading={
        onTogglePin && (
          <DropdownMenuItem onClick={onTogglePin}>
            <IconPin />
            {thread.pinnedAt === null ? "Pin" : "Unpin"}
          </DropdownMenuItem>
        )
      }
      trailing={
        <>
          {onRestore && (
            <DropdownMenuItem onClick={onRestore}>
              <IconRestore />
              Restore
            </DropdownMenuItem>
          )}
          {onArchive && (
            <DropdownMenuItem onClick={onArchive}>
              <IconArchive />
              Archive
            </DropdownMenuItem>
          )}
        </>
      }
    />
  );
}
