import { createFileRoute } from "@tanstack/react-router";

import { GitAllReposWorkspace } from "@/modules/git-center/components/git-all-repos-workspace";

export const Route = createFileRoute("/_authed/git/")({
  component: GitCenterIndexPage,
});

function GitCenterIndexPage() {
  return <GitAllReposWorkspace />;
}
