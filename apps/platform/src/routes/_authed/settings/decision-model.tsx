import { createFileRoute, redirect } from "@tanstack/react-router";

export const Route = createFileRoute("/_authed/settings/decision-model")({
  beforeLoad: () => {
    throw redirect({ to: "/settings/workspace", replace: true });
  },
});
