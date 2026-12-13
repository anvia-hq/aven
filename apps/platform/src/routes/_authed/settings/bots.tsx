import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { BotsSettingsList } from "@/modules/bots/components/bots-settings-list";

export const Route = createFileRoute("/_authed/settings/bots")({
  component: Bots,
});

function Bots() {
  return (
    <SettingsPage
      title="Bots"
      description="Model, reasoning, compaction, and computer for each bot."
    >
      <BotsSettingsList />
    </SettingsPage>
  );
}
