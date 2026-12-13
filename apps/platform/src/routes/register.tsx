import { createFileRoute, Link } from "@tanstack/react-router";

import { usePlatformConfig } from "@/modules/platform/hooks/use-platform-config";
import { useContinueAfterAuth } from "@/modules/auth/hooks/use-continue-after-auth";
import { validateInvitationSearch } from "@/modules/auth/invitation-search";
import { redirectIfSignedIn } from "@/modules/auth/redirect-if-signed-in";
import { AuthShell } from "@/modules/auth/components/auth-shell";
import { AuthForm } from "@/modules/auth/components/auth-form";
import { GithubSignIn } from "@/modules/auth/components/github-sign-in";

export const Route = createFileRoute("/register")({
  validateSearch: validateInvitationSearch,
  beforeLoad: ({ search }) => redirectIfSignedIn(search),
  component: Register,
});

function Register() {
  const search = Route.useSearch();
  const { invitation } = search;
  const onSuccess = useContinueAfterAuth(search);
  const { config } = usePlatformConfig();
  const bootstrap = Boolean(
    config && !config.registrationEnabled && config.ownerBootstrap && !invitation,
  );
  const closed = Boolean(
    config && !config.registrationEnabled && !config.ownerBootstrap && !invitation,
  );
  const hosted = config?.platformSettings === false;

  return (
    <AuthShell
      title="Create your account"
      description={
        hosted
          ? "Sign up to start running agents on Aven Cloud."
          : "Set up Aven on your own machines in a minute."
      }
      footer={
        <>
          Already have an account?{" "}
          <Link
            to="/login"
            search={{ invitation }}
            className="font-medium text-foreground underline-offset-4 hover:underline"
          >
            Sign in
          </Link>
        </>
      }
    >
      {closed ? (
        <p role="status" className="text-sm text-muted-foreground">
          {hosted
            ? "Registration is currently closed for new accounts. Ask an administrator or teammate for an invite link."
            : "Registration is closed. Ask a teammate for an invite link to join."}
        </p>
      ) : (
        <>
          {bootstrap && (
            <p
              role="status"
              className="rounded-md border border-border bg-muted/40 px-3 py-2 text-xs text-muted-foreground"
            >
              Sign-ups are closed. Register with the platform owner email configured during setup to
              create the first account.
            </p>
          )}
          {config?.emailLogin && <AuthForm mode="sign-up" onSuccess={onSuccess} />}
          {config?.githubLogin && (
            <GithubSignIn invitation={invitation} divided={config.emailLogin} />
          )}
        </>
      )}
    </AuthShell>
  );
}
