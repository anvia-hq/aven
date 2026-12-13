import { GithubMark } from "@/components/brand-icons";
import { useState } from "react";

import { Button } from "@aven/ui/button";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { Switch } from "@aven/ui/switch";
import { TextField } from "@aven/ui/text-field";
import { useRequest } from "@/hooks/use-request";
import { isLoopbackHost } from "@/lib/loopback";
import { useCreateGithubApp } from "@/modules/projects/hooks/use-create-github-app";
import type { GithubStatus } from "@/modules/projects/types";

export function GithubSection() {
  const status = useRequest<GithubStatus>("/github");
  const { create, working } = useCreateGithubApp();
  const [organization, setOrganization] = useState("");
  const [anyAccount, setAnyAccount] = useState(false);

  const github = status?.data;

  if (!github) return null;

  const { configured, canSetUp } = github;
  const localhost = isLoopbackHost(window.location.hostname);

  return (
    <SettingsSection
      title="GitHub"
      description="GitHub App used for sign-in, repo imports, and pull requests."
    >
      {configured && (
        <SettingsRow
          title="GitHub App is set up"
          description="Connected. Each person also clicks Connect GitHub in Settings > Workspace so pull requests and per-person runners act as them. Make the app public on GitHub to allow installs on other organizations."
        />
      )}
      {!configured && !canSetUp && (
        <SettingsRow
          title="GitHub App is not set up"
          description="Set the GITHUB_APP_* variables described in .env.example."
        />
      )}
      {!configured && canSetUp && (
        <>
          <SettingsRow
            title="Create the GitHub App"
            description={
              localhost
                ? "Confirm permissions on GitHub, then install. Enter an org name if an organization should own it. GitHub App names are globally unique, so change the suggested localhost name on GitHub's confirmation page."
                : "Confirm permissions on GitHub, then install. Enter an org name if an organization should own it."
            }
          >
            <div className="flex items-end gap-2">
              <TextField
                label="Organization (optional)"
                placeholder="acme"
                value={organization}
                onChange={(event) => setOrganization(event.target.value)}
              />
              <Button
                type="button"
                disabled={working}
                onClick={() =>
                  void create({
                    organization: organization.trim() || undefined,
                    public: anyAccount,
                  })
                }
              >
                <GithubMark /> Create GitHub App
              </Button>
            </div>
          </SettingsRow>
          <SettingsRow
            title="Allow installing on other accounts and organizations"
            description="Allow installs across multiple organizations. Requires this server's credentials to use."
          >
            <Switch
              aria-label="Allow installing on other accounts and organizations"
              checked={anyAccount}
              onCheckedChange={setAnyAccount}
            />
          </SettingsRow>
        </>
      )}
    </SettingsSection>
  );
}
