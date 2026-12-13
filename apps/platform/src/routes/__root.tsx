import { createRootRoute, Outlet } from "@tanstack/react-router";

import { Toaster } from "@aven/ui/toast";
import { TooltipProvider } from "@aven/ui/tooltip";
import { useTheme } from "@/modules/theme/hooks/use-theme";

export const Route = createRootRoute({
  component: Root,
});

function Root() {
  useTheme();

  return (
    <TooltipProvider delay={300}>
      <Toaster>
        <div className="min-h-screen bg-background text-foreground">
          <Outlet />
        </div>
      </Toaster>
    </TooltipProvider>
  );
}
