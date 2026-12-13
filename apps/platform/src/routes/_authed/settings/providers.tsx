import { createFileRoute, redirect } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { ProvidersList } from "@/modules/providers/components/providers-list";

export const Route = createFileRoute("/_authed/settings/providers")({
  beforeLoad: ({ location }) => {
    const tab = new URLSearchParams(location.searchStr).get("tab");

    if (tab === "defaults") throw redirect({ to: "/settings/model", replace: true });
  },
  component: Providers,
});

function Providers() {
  return (
    <SettingsPage
      title="Providers"
      description="Subscriptions and API keys for your threads and bots across workspaces."
    >
      <ProvidersList />
    </SettingsPage>
  );
}
