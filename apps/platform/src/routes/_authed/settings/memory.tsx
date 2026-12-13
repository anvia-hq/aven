import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { MemoryHistoryDialog } from "@/modules/memory/components/memory-history-dialog";
import { MemoryList } from "@/modules/memory/components/memory-list";
import { useMemoryFolders } from "@/modules/memory/hooks/use-memory-folders";

export const Route = createFileRoute("/_authed/settings/memory")({
  component: Memory,
});

function Memory() {
  const { sections, loaded, folderOf } = useMemoryFolders();
  return (
    <SettingsPage
      title="Memory"
      description="Personal notes your agents save and recall across workspaces."
      actions={<MemoryHistoryDialog folderOf={folderOf} />}
    >
      {loaded && <MemoryList sections={sections} />}
    </SettingsPage>
  );
}
