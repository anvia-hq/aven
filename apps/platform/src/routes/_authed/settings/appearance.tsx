import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { AppearanceSection } from "@/modules/settings/components/appearance-section";

export const Route = createFileRoute("/_authed/settings/appearance")({
  component: Appearance,
});

function Appearance() {
  return (
    <SettingsPage title="Appearance" description="Theme, typography, and sounds on this device.">
      <AppearanceSection />
    </SettingsPage>
  );
}
