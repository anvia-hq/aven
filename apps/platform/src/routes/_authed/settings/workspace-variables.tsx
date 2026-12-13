import { createFileRoute, redirect } from "@tanstack/react-router";

export const Route = createFileRoute("/_authed/settings/workspace-variables")({
  beforeLoad: () => {
    throw redirect({ to: "/settings/variables", search: { tab: "workspace" }, replace: true });
  },
});
