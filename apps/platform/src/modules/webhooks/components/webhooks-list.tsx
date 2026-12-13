import { IconTrash } from "@tabler/icons-react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { Skeleton } from "@aven/ui/skeleton";
import { Switch } from "@aven/ui/switch";
import { timeAgo } from "@/lib/format";

import { useWebhooks } from "../hooks/use-webhooks";
import type { Webhook } from "../types";

function lastDelivery(webhook: Webhook) {
  if (!webhook.lastDeliveryAt) return "No deliveries yet";

  const at = timeAgo(webhook.lastDeliveryAt, true);

  if (webhook.lastStatus === "delivered") return `Sent to your main bot ${at}`;

  if (webhook.lastStatus === "busy") return `Your main bot was busy ${at}`;

  return `Could not be sent ${at}`;
}

function WebhookRow({ webhook }: { webhook: Webhook }) {
  const { setEnabled, remove } = useWebhooks();

  return (
    <li className="flex items-start gap-3 border-b py-3 last:border-b-0">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex flex-wrap items-center gap-2">
          <span className="truncate text-sm font-medium">{webhook.name}</span>
          {webhook.lastStatus === "failed" && <Badge variant="destructive">Failed</Badge>}
          {!webhook.enabled && <Badge variant="secondary">Off</Badge>}
        </div>
        <p className="truncate font-mono text-xs text-muted-foreground">/api{webhook.path}/…</p>
        <p className="text-xs text-muted-foreground tabular-nums">{lastDelivery(webhook)}</p>
      </div>
      <ActionTooltip label={webhook.enabled ? "Pause webhook" : "Enable webhook"}>
        <span className="inline-flex">
          <Switch
            size="sm"
            aria-label={`Use ${webhook.name}`}
            checked={webhook.enabled}
            onCheckedChange={(enabled) => void setEnabled(webhook, enabled)}
          />
        </span>
      </ActionTooltip>
      <ActionTooltip label="Remove">
        <Button
          variant="ghost"
          size="icon-xs"
          aria-label={`Remove ${webhook.name}`}
          onClick={() => void remove(webhook)}
        >
          <IconTrash />
        </Button>
      </ActionTooltip>
    </li>
  );
}

export function WebhooksList() {
  const { webhooks, loaded } = useWebhooks();

  if (!loaded) {
    return (
      <div className="flex flex-col gap-3">
        <Skeleton className="h-16 rounded-xl" />
        <Skeleton className="h-16 rounded-xl" />
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-8">
      {webhooks.length === 0 ? (
        <p className="rounded-xl bg-muted/30 px-4 py-6 text-sm text-muted-foreground">
          No webhooks yet. Add one for each service that should notify your main bot.
        </p>
      ) : (
        <ul aria-label="Webhooks" className="flex flex-col">
          {webhooks.map((webhook) => (
            <WebhookRow key={webhook.id} webhook={webhook} />
          ))}
        </ul>
      )}
    </div>
  );
}
