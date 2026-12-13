import { IconAlertTriangle, IconCheck, IconCopy } from "@tabler/icons-react";
import { Button } from "@aven/ui/button";
import { useClipboard } from "@aven/ui/use-clipboard";
import { isLoopbackHost } from "@/lib/loopback";

type Props = {
  token: string;
  dirs?: string;
};

const INSTALL_SCRIPT = "https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh";

function shellArg(value: string) {
  return /^[A-Za-z0-9_./:@-]+$/.test(value) ? value : `'${value.replaceAll("'", "'\\''")}'`;
}

export function RuntimeCommand({ token, dirs }: Props) {
  const { copied, copy } = useClipboard();
  const trimmedDirs = dirs?.trim() ?? "";
  const dirPart = trimmedDirs ? ` --dir ${shellArg(trimmedDirs)}` : "";
  const url = shellArg(`${window.location.origin}/api`);
  const command = `curl -fsSL ${INSTALL_SCRIPT} | bash -s -- --runner --url ${url} --token ${shellArg(token)}${dirPart}`;
  const loopback = isLoopbackHost(window.location.hostname);

  return (
    <div className="flex flex-col gap-3">
      {loopback && (
        <div
          role="status"
          className="flex items-start gap-2 rounded-md border border-border bg-muted/40 px-3 py-2 text-xs text-muted-foreground"
        >
          <IconAlertTriangle aria-hidden className="mt-0.5 size-3.5 shrink-0 text-foreground" />
          <span>
            You opened Aven on{" "}
            <code className="font-mono text-foreground">{window.location.hostname}</code>. Another
            computer or VM cannot reach localhost—replace{" "}
            <code className="font-mono text-foreground">--url</code> with a domain or VPN address
            that machine can reach.
          </span>
        </div>
      )}
      <pre
        aria-label="Runtime command"
        className="overflow-x-auto rounded-md border bg-muted p-3 font-mono text-xs whitespace-pre-wrap break-all"
      >
        {command}
      </pre>
      <div>
        <Button type="button" variant="outline" onClick={() => void copy(command)}>
          {copied ? <IconCheck /> : <IconCopy />} {copied ? "Copied" : "Copy command"}
        </Button>
      </div>
    </div>
  );
}
