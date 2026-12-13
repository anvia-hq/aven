import { Link } from "@tanstack/react-router";

import { GithubMark } from "@/components/brand-icons";
import { Button } from "@aven/ui/button";
import { SettingsRow, SettingsSection } from "@aven/ui/settings-section";
import { usePlatformConfig } from "@/modules/platform/hooks/use-platform-config";
import { useGithubAccount } from "@/modules/projects/hooks/use-github-account";
import { useGithubStatus } from "@/modules/projects/hooks/use-github-status";

function setupDescription(canOpenInstallation: boolean, externalAdminUrl: string | null) {
  if (canOpenInstallation) {
    return (
      <>
        Set it up in{" "}
        <Link to="/settings/platform" className="underline">
          Platform &gt; Installation
        </Link>
        .
      </>
    );
  }

  if (externalAdminUrl) {
    return (
      <>
        Set it up in{" "}
        <a href={externalAdminUrl} target="_blank" rel="noreferrer noopener" className="underline">
          Operator Console
        </a>
        .
      </>
    );
  }

  return "Ask an installation owner to set it up.";
}

export function WorkspaceGithubSection() {
  const status = useGithubStatus();
  const account = useGithubAccount();
  const { config } = usePlatformConfig();
  const github = status?.data;

  if (!github) return null;

  const canOpenInstallation = github.canSetUp && config?.platformSettings !== false;
  const externalAdminUrl =
    github.canSetUp && config?.platformSettings === false ? (config.manageUrl ?? null) : null;

  return (
    <SettingsSection title="GitHub" description="Repository access and pull requests.">
      {github.configured ? (
        <>
          <SettingsRow
            title="GitHub App"
            description="Install on accounts and organizations to import repositories."
          >
            {github.installUrl && (
              <Button
                nativeButton={false}
                variant="outline"
                render={<a href={github.installUrl} />}
              >
                <GithubMark /> Install on GitHub
              </Button>
            )}
          </SettingsRow>
          <SettingsRow
            title={
              account?.data?.connected
                ? `Connected as @${account.data.login}`
                : "Your GitHub account"
            }
            description="Used when an agent opens pull requests for you."
          >
            <Button
              nativeButton={false}
              variant="outline"
              render={<a href="/api/github/connect?next=/settings/workspace" />}
            >
              <GithubMark /> {account?.data?.connected ? "Reconnect" : "Connect GitHub"}
            </Button>
          </SettingsRow>
        </>
      ) : (
        <SettingsRow
          title="GitHub App is not set up"
          description={setupDescription(canOpenInstallation, externalAdminUrl)}
        />
      )}
    </SettingsSection>
  );
}
