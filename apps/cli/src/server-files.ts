import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";

import { stringFlag } from "./args";
import { projectName, recordProject } from "./compose";
import { newServerEnv, parseEnv, setEnv, writePrivateFile } from "./env-file";
import { serveDomain } from "./exposure";
import { isExposed, isLoopback } from "./server-plan";
import type { Args, ServerEnvOptions } from "./types";

type EnvChange = { key: string; from: string | undefined; to: string };

function fill(values: Record<string, string>, key: string, value: string) {
  if (values[key] === undefined) values[key] = value;
}

export function installEnvValues(args: Args, options: ServerEnvOptions) {
  const values: Record<string, string> = {};
  const port = stringFlag(args, "port");
  const httpsPort = stringFlag(args, "https-port");
  const apiPort = stringFlag(args, "api-port");
  const domain = stringFlag(args, "domain");
  const bind = stringFlag(args, "bind");
  const origin = stringFlag(args, "origin");
  const ownerEmail = stringFlag(args, "owner-email");
  const release = stringFlag(args, "release");

  if (port !== undefined) values.AVEN_PORT = port;

  if (httpsPort !== undefined) values.AVEN_HTTPS_PORT = httpsPort;

  if (apiPort !== undefined) values.AVEN_API_PORT = apiPort;

  if (bind !== undefined) values.AVEN_BIND = bind;

  if (domain !== undefined) values.AVEN_SITE_ADDRESS = domain;

  if (ownerEmail !== undefined) values.PLATFORM_OWNER_EMAILS = ownerEmail;

  if (release !== undefined) values.AVEN_VERSION = release;

  if (origin !== undefined) {
    values.BETTER_AUTH_URL = origin;
    values.TRUSTED_ORIGINS = origin;
  }

  if (domain !== undefined) {
    fill(values, "AVEN_PORT", String(options.port));
    fill(values, "AVEN_HTTPS_PORT", String(options.httpsPort ?? 443));
    values.AVEN_HTTPS_BIND = "0.0.0.0";
    fill(values, "AVEN_BIND", options.bind ?? "0.0.0.0");
    fill(values, "BETTER_AUTH_URL", options.origin);
    fill(values, "TRUSTED_ORIGINS", options.origin);
  }

  return values;
}

export function envChangeLines(changed: EnvChange[]) {
  return changed.map(({ key, from, to }) => `${key}: ${from ?? "unset"} -> ${to}`);
}

function isLoopbackOrigin(url: string | undefined) {
  if (!url) return true;

  try {
    const { hostname } = new URL(url);
    return (
      hostname === "localhost" || isLoopback(hostname) || hostname === "::1" || hostname === "[::1]"
    );
  } catch {
    return false;
  }
}

export async function writeServerFiles(
  dir: string,
  files: { compose: string; envTemplate: string },
  options: ServerEnvOptions,
  values: Record<string, string> = {},
  projects?: Parameters<typeof recordProject>[1],
): Promise<{ created: boolean; changed: EnvChange[] }> {
  await mkdir(dir, { recursive: true });
  await recordProject(dir, projects);
  await writeFile(join(dir, "docker-compose.yml"), files.compose);

  const envPath = join(dir, ".env");
  const existing = await readFile(envPath, "utf8").catch(() => undefined);

  if (existing === undefined) {
    const fresh = setEnv(newServerEnv(files.envTemplate, options), {
      COMPOSE_PROJECT_NAME: projectName(dirname(resolve(dir))),
    });
    await writePrivateFile(envPath, fresh);
    return { created: true, changed: [] };
  }

  const before = parseEnv(existing);
  const nextValues = { ...values };
  const bind = nextValues.AVEN_BIND;

  if (
    bind !== undefined &&
    bind !== "0.0.0.0" &&
    !isLoopback(bind) &&
    nextValues.AVEN_SITE_ADDRESS === undefined &&
    nextValues.BETTER_AUTH_URL === undefined &&
    isLoopbackOrigin(before.BETTER_AUTH_URL)
  ) {
    const effectivePort = nextValues.AVEN_PORT ?? before.AVEN_PORT ?? String(options.port);
    const origin = `http://${bind}:${effectivePort}`;
    nextValues.BETTER_AUTH_URL = origin;
    nextValues.TRUSTED_ORIGINS = origin;
  }

  const wasLocalOnly =
    Boolean(before.AVEN_BIND) && isLoopback(before.AVEN_BIND!) && !serveDomain(before);
  const nextDomain = serveDomain({
    AVEN_SITE_ADDRESS: nextValues.AVEN_SITE_ADDRESS ?? before.AVEN_SITE_ADDRESS ?? "",
  });
  const nextBind = nextValues.AVEN_BIND ?? before.AVEN_BIND;

  if (wasLocalOnly && isExposed({ domain: nextDomain, bind: nextBind })) {
    nextValues.AVEN_REGISTRATION = "closed";
  }

  const updated = setEnv(existing, nextValues);
  const after = parseEnv(updated);
  const changed = Object.keys(nextValues).flatMap((key) =>
    after[key] !== before[key] ? [{ key, from: before[key], to: after[key]! }] : [],
  );

  if (changed.length > 0) await writePrivateFile(envPath, updated);

  return { created: false, changed };
}
