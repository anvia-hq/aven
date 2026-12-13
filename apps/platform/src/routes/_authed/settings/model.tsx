import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { DefaultModelSection } from "@/modules/settings/components/default-model-section";
import { SmallModelsSection } from "@/modules/settings/components/small-models-section";
import { ThreadCompactionSection } from "@/modules/settings/components/thread-compaction-section";

export const Route = createFileRoute("/_authed/settings/model")({
  component: ModelSettings,
});

function ModelSettings() {
  return (
    <SettingsPage
      title="Model"
      description="Default model, small model, and thread compaction across workspaces."
    >
      <DefaultModelSection />
      <SmallModelsSection />
      <ThreadCompactionSection />
    </SettingsPage>
  );
}
