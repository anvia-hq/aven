import { IconCopy, IconTrash } from "@tabler/icons-react";

import { ActionTooltip } from "@/components/action-tooltip";
import { Avatar, AvatarFallback, AvatarImage } from "@aven/ui/avatar";
import { Badge } from "@aven/ui/badge";
import { Button } from "@aven/ui/button";
import { SettingsList, SettingsRow } from "@aven/ui/settings-section";
import { initials } from "@/lib/format";

import { useMembers } from "../hooks/use-members";
import { ROLE_LABELS } from "../types";

export function MembersTable() {
  const { members, copyLink, remove } = useMembers();

  return (
    <SettingsList label="Members">
      {members.map((member) => (
        <div key={member.id} role="listitem" className="contents">
          <SettingsRow
            leading={
              <Avatar size="sm">
                {member.image && <AvatarImage src={member.image} alt="" />}
                <AvatarFallback>{initials(member.name)}</AvatarFallback>
              </Avatar>
            }
            title={
              <>
                {member.name}
                {member.status === "pending" && <Badge variant="secondary">Pending</Badge>}
              </>
            }
            description={`${member.email} · ${ROLE_LABELS[member.role] ?? member.role}`}
          >
            {member.status === "pending" && (
              <ActionTooltip label="Copy invite link">
                <Button
                  variant="ghost"
                  size="icon-sm"
                  aria-label={`Copy invite link for ${member.email}`}
                  onClick={() => copyLink(member)}
                >
                  <IconCopy />
                </Button>
              </ActionTooltip>
            )}
            {member.role !== "owner" && (
              <ActionTooltip label="Remove member">
                <Button
                  variant="ghost"
                  size="icon-sm"
                  aria-label={`Remove ${member.name}`}
                  onClick={() => remove(member)}
                >
                  <IconTrash />
                </Button>
              </ActionTooltip>
            )}
          </SettingsRow>
        </div>
      ))}
    </SettingsList>
  );
}
