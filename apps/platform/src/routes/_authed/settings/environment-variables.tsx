import { createFileRoute, redirect } from "@tanstack/react-router";

export const Route = createFileRoute("/_authed/settings/environment-variables")({
  beforeLoad: () => {
    throw redirect({ to: "/settings/variables", replace: true });
  },
});
