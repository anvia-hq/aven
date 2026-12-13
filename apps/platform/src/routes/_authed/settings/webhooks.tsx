import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage } from "@aven/ui/settings-section";
import { WebhookDialog } from "@/modules/webhooks/components/webhook-dialog";
import { WebhooksList } from "@/modules/webhooks/components/webhooks-list";

export const Route = createFileRoute("/_authed/settings/webhooks")({
  component: Webhooks,
});

function Webhooks() {
  return (
    <SettingsPage
      title="Webhooks"
      description="Send external events to your main bot to triage and verify issues."
      actions={<WebhookDialog />}
    >
      <WebhooksList />
    </SettingsPage>
  );
}
