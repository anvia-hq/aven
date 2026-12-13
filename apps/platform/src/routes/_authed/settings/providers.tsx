import { createFileRoute, useNavigate } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@aven/ui/tabs";
import { ProvidersList } from "@/modules/providers/components/providers-list";
import { SmallModelsSection } from "@/modules/settings/components/small-models-section";
import { ThreadCompactionSection } from "@/modules/settings/components/thread-compaction-section";

type ProvidersTab = "providers" | "defaults";

export const Route = createFileRoute("/_authed/settings/providers")({
  validateSearch: (search: Record<string, unknown>): { tab?: ProvidersTab } => ({
    tab: search.tab === "defaults" ? "defaults" : undefined,
  }),
  component: Providers,
});

function Providers() {
  const { tab } = Route.useSearch();
  const navigate = useNavigate();
  const active: ProvidersTab = tab === "defaults" ? "defaults" : "providers";

  return (
    <SettingsPage
      title="Providers"
      description={
        active === "defaults"
          ? "Default small model and thread compaction across workspaces."
          : "Subscriptions and API keys for your threads and bots across workspaces."
      }
    >
      <Tabs
        value={active}
        onValueChange={(next) => {
          void navigate({
            to: "/settings/providers",
            search: next === "defaults" ? { tab: "defaults" } : {},
            replace: true,
          });
        }}
        className="flex-col gap-5"
      >
        <TabsList className="h-9">
          <TabsTrigger value="providers" className="px-3">
            Providers
          </TabsTrigger>
          <TabsTrigger value="defaults" className="px-3">
            Defaults
          </TabsTrigger>
        </TabsList>
        <TabsContent value="providers">
          <ProvidersList />
        </TabsContent>
        <TabsContent value="defaults">
          <SmallModelsSection />
          <ThreadCompactionSection />
        </TabsContent>
      </Tabs>
    </SettingsPage>
  );
}
