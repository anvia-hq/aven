import { createFileRoute, redirect } from "@tanstack/react-router";

export const Route = createFileRoute("/_authed/settings/github")({
  beforeLoad: () => {
    throw redirect({ to: "/settings/workspace", replace: true });
  },
});
