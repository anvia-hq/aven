import { IconDeviceDesktop, IconDeviceDesktopOff, IconDevices } from "@tabler/icons-react";
import { cn } from "cn";

import { useRuntime } from "@/modules/runtimes/hooks/use-runtime";

type Props = {
  runtimeId: string | null;
  className?: string;
  iconClassName?: string;
};

export function RunnerStatus({ runtimeId, className, iconClassName }: Props) {
  if (runtimeId === null) {
    return (
      <span className={cn("flex min-w-0 items-center", className)}>
        <span className={iconClassName}>
          <IconDevices aria-hidden className="size-3.5" />
        </span>
        <span className="truncate">Any computer</span>
      </span>
    );
  }

  return (
    <KnownRunnerStatus runtimeId={runtimeId} className={className} iconClassName={iconClassName} />
  );
}

function KnownRunnerStatus({ runtimeId, className, iconClassName }: Props & { runtimeId: string }) {
  const { runtime, loaded } = useRuntime(runtimeId);

  if (!loaded) return null;

  if (!runtime) {
    return (
      <span className={cn("flex min-w-0 items-center text-destructive", className)}>
        <span className={iconClassName}>
          <IconDeviceDesktopOff aria-hidden className="size-3.5" />
        </span>
        <span className="truncate">Runner revoked</span>
      </span>
    );
  }

  const Icon = runtime.online ? IconDeviceDesktop : IconDeviceDesktopOff;

  return (
    <span
      title={runtime.online ? "Online" : "Offline"}
      className={cn("flex min-w-0 items-center", className)}
    >
      <span className={iconClassName}>
        <Icon aria-hidden className="size-3.5" />
      </span>
      <span className="truncate">{runtime.name}</span>
      {runtime.online ? (
        <span className="sr-only">online</span>
      ) : (
        <span className="ml-1.5 shrink-0 text-muted-foreground/60">offline</span>
      )}
    </span>
  );
}
