import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { SkillsList } from "@/modules/skills/components/skills-list";

export const Route = createFileRoute("/_authed/settings/skills")({
  component: Skills,
});

function Skills() {
  return (
    <SettingsPage
      title="Skills"
      description="Reusable instructions agents load when a task matches."
    >
      <SkillsList />
    </SettingsPage>
  );
}
