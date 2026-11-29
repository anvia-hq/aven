import { UnavailableError } from "@aven/server-kit/errors";

import { isRelease } from "../release";

export const FLEET_BOOT_TIMEOUT_MS = 300_000;

export const FLEET_FRESH_JOURNAL_COMMAND = [
  "/bin/sh",
  "-c",
  'old=$(cat /root/.aven/runner.pid 2>/dev/null); if [ -n "$old" ] && [ "$(cat /proc/$old/comm 2>/dev/null)" = aven ]; then kill $old 2>/dev/null || true; sleep 1; fi; rm -rf /root/.aven/runtime/runs.db* /home/user/.aven/runtime/runs.db*',
];

const FLEET_BOOT_SCRIPT = `export DEBIAN_FRONTEND=noninteractive
mkdir -p /workspace /root/.aven
as_root() { if [ "$(id -u)" = 0 ]; then "$@"; else sudo -n "$@"; fi; }
need=""
for tool in curl git tar sha256sum; do
  command -v $tool >/dev/null 2>&1 || need=1
done
if [ -n "$need" ]; then
  as_root apt-get update -qq && as_root apt-get install -y -qq ca-certificates curl git tar coreutils || exit 1
fi
want=$AVEN_RELEASE
fetch_aven() {
  case "$(uname -m)" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo "unsupported CPU" >&2; return 1 ;;
  esac
  releases=https://github.com/anvia-hq/aven/releases
  if [ "$1" = latest ]; then
    tag=$(basename "$(curl -fsSL -o /dev/null -w "%{url_effective}" $releases/latest)")
  else
    tag=$1
  fi
  file=aven-$(echo "$tag" | sed s/^v//)-linux-$arch.tar.gz
  tmp=$(mktemp -d)
  (
    curl -fsSL "$releases/download/$tag/$file" -o "$tmp/$file" &&
    curl -fsSL "$releases/download/$tag/checksums.txt" -o "$tmp/checksums.txt" &&
    (cd "$tmp" && grep " $file$" checksums.txt | sha256sum -c -) &&
    tar -xzf "$tmp/$file" -C "$tmp" &&
    as_root install -m 755 "$tmp/aven" /usr/local/bin/aven
  )
  status=$?
  rm -rf "$tmp"
  return $status
}
if ! command -v aven >/dev/null 2>&1; then
  { [ -n "$want" ] && fetch_aven "v$want"; } || fetch_aven latest || exit 1
elif [ -n "$want" ] && [ "$(aven version 2>/dev/null | head -n 1)" != "$want" ]; then
  fetch_aven "v$want" || echo "could not update aven to $want" >&2
fi
pidfile=/root/.aven/runner.pid
old=$(cat $pidfile 2>/dev/null)
if [ -n "$old" ] && [ "$(cat /proc/$old/comm 2>/dev/null)" = aven ]; then kill $old; sleep 1; fi
cd /workspace
setsid nohup aven runner run >> /root/.aven/runner.log 2>&1 < /dev/null &
echo $! > $pidfile`;

export const FLEET_BOOT_COMMAND = ["/bin/sh", "-c", FLEET_BOOT_SCRIPT];

const unusable = (value: string) => /\s/.test(value) || value.includes("\0");

export function fleetBootEnv(url: string, token: string, release?: string) {
  if (unusable(url) || unusable(token))
    throw new UnavailableError("The runner address or token is not usable");

  const env: Record<string, string> = {
    AVEN_URL: url,
    AVEN_RUNTIME_TOKEN: token,
    AVEN_DIRS: "/workspace",
  };

  if (isRelease(release)) env.AVEN_RELEASE = release;

  return env;
}
