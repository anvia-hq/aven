import { createFileRoute, useNavigate } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@aven/ui/tabs";
import { VariablesSection } from "@/modules/variables/components/variables-section";

type VariablesTab = "personal" | "workspace";

export const Route = createFileRoute("/_authed/settings/variables")({
  validateSearch: (search: Record<string, unknown>): { tab?: VariablesTab } => ({
    tab: search.tab === "workspace" ? "workspace" : undefined,
  }),
  component: Variables,
});

function Variables() {
  const { tab } = Route.useSearch();
  const navigate = useNavigate();
  const active: VariablesTab = tab === "workspace" ? "workspace" : "personal";

  return (
    <SettingsPage
      title="Variables"
      description={
        active === "workspace"
          ? "Shared across all projects in this workspace. Admins only."
          : "Only for your threads in this workspace. Overrides project and workspace values."
      }
    >
      <Tabs
        value={active}
        onValueChange={(next) => {
          void navigate({
            to: "/settings/variables",
            search: next === "workspace" ? { tab: "workspace" } : {},
            replace: true,
          });
        }}
        className="flex-col gap-5"
      >
        <TabsList className="h-9">
          <TabsTrigger value="personal" className="px-3">
            Personal
          </TabsTrigger>
          <TabsTrigger value="workspace" className="px-3">
            Workspace
          </TabsTrigger>
        </TabsList>
        <TabsContent value="personal">
          <VariablesSection
            scope={{ kind: "personal" }}
            title="Your variables"
            empty="None yet. Add a personal token or key."
          />
        </TabsContent>
        <TabsContent value="workspace">
          <VariablesSection
            scope={{ kind: "workspace" }}
            title="Workspace variables"
            empty="None yet. Add values shared across projects."
          />
        </TabsContent>
      </Tabs>
    </SettingsPage>
  );
}
