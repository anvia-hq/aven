type InhibitorHandle = { kill(): void };

export function createSleepInhibitor(options?: {
  enabled?: boolean;
  platform?: NodeJS.Platform;
  pid?: number;
  spawn?: (argv: string[]) => InhibitorHandle | undefined;
}) {
  const enabled = options?.enabled ?? true;
  const platform = options?.platform ?? process.platform;
  const pid = options?.pid ?? process.pid;
  const spawn =
    options?.spawn ??
    ((argv: string[]) => {
      try {
        return Bun.spawn(argv, { stdin: "ignore", stdout: "ignore", stderr: "ignore" });
      } catch {
        return undefined;
      }
    });
  let active: InhibitorHandle | undefined;

  function stop() {
    if (!active) return;

    const handle = active;
    active = undefined;
    try {
      handle.kill();
    } catch {}
  }

  return {
    setBusy(busy: boolean) {
      if (!enabled || platform !== "darwin") return;

      if (!busy) {
        stop();
        return;
      }

      if (active) return;

      active = spawn(["/usr/bin/caffeinate", "-i", "-w", String(pid)]);
    },
    close() {
      stop();
    },
  };
}
