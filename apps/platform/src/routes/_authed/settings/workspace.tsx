import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { DecisionModelSection } from "@/modules/decision-model/components/decision-model-section";
import { WorkspaceGithubSection } from "@/modules/settings/components/workspace-github-section";

export const Route = createFileRoute("/_authed/settings/workspace")({
  component: WorkspaceGeneral,
});

function WorkspaceGeneral() {
  return (
    <SettingsPage title="Workspace" description="GitHub access and multiplayer routing.">
      <WorkspaceGithubSection />
      <DecisionModelSection />
    </SettingsPage>
  );
}
