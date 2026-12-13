import { createFileRoute } from "@tanstack/react-router";

import { SettingsPage, SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { MobileLinkDialog } from "@/modules/profile/components/mobile-link-dialog";
import { ProfileForm } from "@/modules/settings/components/profile-form";
import { TimezoneSection } from "@/modules/settings/components/timezone-section";

export const Route = createFileRoute("/_authed/settings/general")({
  component: General,
});

function General() {
  const { user } = Route.useRouteContext();

  return (
    <SettingsPage title="General" description="Your account, timezone, and linked devices.">
      <SettingsSection title="Account" description="How you appear in this workspace.">
        <ProfileForm name={user.name} email={user.email} image={user.image ?? null} />
      </SettingsSection>
      <TimezoneSection />
      <SettingsSection title="Devices">
        <SettingsRow title="Aven for iOS" description="Sign in on your phone by scanning a code.">
          <MobileLinkDialog />
        </SettingsRow>
      </SettingsSection>
    </SettingsPage>
  );
}
