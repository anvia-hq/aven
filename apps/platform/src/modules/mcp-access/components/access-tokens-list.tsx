import { IconTrash } from "@tabler/icons-react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { Skeleton } from "@aven/ui/skeleton";
import { timeAgo } from "@/lib/format";

import { useAccessTokens } from "../hooks/use-access-tokens";
import type { AccessToken } from "../types";
import { PERMISSIONS } from "./access-token-dialog";
import { ConnectSnippets } from "./connect-snippets";

const labelOf = (id: string) => PERMISSIONS.find((item) => item.id === id)?.label ?? id;

function AccessTokenRow({ token }: { token: AccessToken }) {
  const { remove } = useAccessTokens();

  return (
    <li className="flex items-start gap-3 border-b py-3 last:border-b-0">
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex flex-wrap items-center gap-2">
          <span className="truncate text-sm font-medium">{token.name}</span>
          {token.permissions.map((permission) => (
            <Badge
              key={permission}
              variant={permission === "destructive" ? "destructive" : "secondary"}
            >
              {labelOf(permission)}
            </Badge>
          ))}
        </div>
        <p className="text-xs text-muted-foreground tabular-nums">
          <span className="font-mono">avn_…{token.hint}</span>
          {" · "}
          {token.lastUsedAt ? `Used ${timeAgo(token.lastUsedAt, true)}` : "Never used"}
        </p>
      </div>
      <ActionTooltip label="Revoke token">
        <Button
          variant="ghost"
          size="icon-xs"
          aria-label={`Remove ${token.name}`}
          onClick={() => void remove(token)}
        >
          <IconTrash />
        </Button>
      </ActionTooltip>
    </li>
  );
}

export function AccessTokensList() {
  const { tokens, loaded } = useAccessTokens();

  if (!loaded) {
    return (
      <div className="flex flex-col gap-3">
        <Skeleton className="h-14 rounded-xl" />
        <Skeleton className="h-14 rounded-xl" />
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-8">
      {tokens.length === 0 ? (
        <p className="rounded-xl bg-muted/30 px-4 py-6 text-sm text-muted-foreground">
          No access tokens yet. Make one for each tool that should reach Aven.
        </p>
      ) : (
        <ul aria-label="Access tokens" className="flex flex-col">
          {tokens.map((token) => (
            <AccessTokenRow key={token.id} token={token} />
          ))}
        </ul>
      )}
      <section className="flex flex-col gap-3">
        <h2 className="text-sm font-medium">Connect a tool</h2>
        <p className="text-sm text-muted-foreground">
          Send a token as a Bearer header to this endpoint. Agents can read{" "}
          <span className="font-mono">aven://guide</span> for usage instructions.
        </p>
        <ConnectSnippets token="avn_your_token" />
      </section>
    </div>
  );
}
