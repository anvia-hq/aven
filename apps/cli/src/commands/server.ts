import { readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";

import compose from "../../../../deploy/docker-compose.yml" with { type: "text" };
import envTemplate from "../../../../deploy/env.example" with { type: "text" };
import { stringFlag } from "../args";
import { runCompose as composeIn, dockerProblem, recordProject } from "../compose";
import { addMissingKeys, readEnvFile, setEnv, writePrivateFile } from "../env-file";
import { serveDomain } from "../exposure";
import { portIsFree, waitForHealthy } from "../health";
import { serverDir } from "../home";
import { healthUrl, planServer } from "../server-plan";
import { envChangeLines, installEnvValues, writeServerFiles } from "../server-files";
import { version } from "../version";
import type { Args } from "../types";

async function readServerEnv(dir: string) {
  const env = await readEnvFile(join(dir, ".env"));

  if (env === undefined)
    throw new Error(`No server is installed in ${dir}. Run: aven server install`);

  return env;
}

async function runCompose(dir: string, args: string[]) {
  const code = await composeIn(dir, args);

  if (code !== 0) throw new Error(`docker compose ${args[0]} failed (exit ${code})`);
}

export async function serverInstall(args: Args) {
  const problem = await dockerProblem();

  if (problem) throw new Error(problem);

  const dir = serverDir();
  const existing = await readEnvFile(join(dir, ".env"));
  const installed = existing !== undefined;
  const { options, needed, notes } = planServer(
    {
      port: stringFlag(args, "port"),
      httpsPort: stringFlag(args, "https-port"),
      apiPort: stringFlag(args, "api-port"),
      domain: stringFlag(args, "domain"),
      origin: stringFlag(args, "origin"),
      release: stringFlag(args, "release") ?? (version === "dev" ? "latest" : version),
      ownerEmail: stringFlag(args, "owner-email") ?? existing?.PLATFORM_OWNER_EMAILS,
      bind: stringFlag(args, "bind"),
    },
    installed ? () => true : portIsFree,
  );
  for (const note of notes) console.log(note);
  const currentPorts = new Set(
    [existing?.AVEN_PORT, existing?.AVEN_API_PORT, existing?.AVEN_HTTPS_PORT].flatMap((value) =>
      value ? [Number(value)] : [],
    ),
  );
  const taken = needed.find((port) => (!installed || !currentPorts.has(port)) && !portIsFree(port));

  if (taken !== undefined)
    throw new Error(
      `Port ${taken} is in use. Pick another with --port, --https-port or --api-port.`,
    );

  const values = installEnvValues(args, options);
  const { changed } = await writeServerFiles(dir, { compose, envTemplate }, options, values);

  if (changed.length > 0) {
    console.log(`\nUpdated ${join(dir, ".env")}:`);
    for (const line of envChangeLines(changed)) console.log(`  ${line}`);
  } else if (Object.keys(values).length > 0) {
    console.log(`\nNothing in ${join(dir, ".env")} changed.`);
  }

  await runCompose(dir, ["up", "-d"]);
  await waitUntilHealthy(dir);
  const env = await readServerEnv(dir);
  console.log(`\nAven is running at ${env.BETTER_AUTH_URL}`);

  const domain = serveDomain(env);

  if (domain && env.BETTER_AUTH_URL?.startsWith("https://")) {
    const publicUrl = `${env.BETTER_AUTH_URL.replace(/\/+$/, "")}/api/health`;
    const reachable = await waitForHealthy(publicUrl, { timeoutMs: 5_000, intervalMs: 1_500 });

    if (!reachable) {
      console.log(
        `Note: ${env.BETTER_AUTH_URL} is not reachable over HTTPS yet. ` +
          `Make sure DNS for ${domain} points to this machine and ports ${env.AVEN_PORT || 80}/${env.AVEN_HTTPS_PORT || 443} are open; Caddy issues the certificate automatically (check: aven logs web).`,
      );
    }
  }
}

async function waitUntilHealthy(dir: string) {
  const env = await readServerEnv(dir);
  console.log("Waiting for the server to answer...");

  if (!(await waitForHealthy(healthUrl(env))))
    throw new Error(`The server did not answer at ${healthUrl(env)}. See: aven server logs`);
}

export async function serverStart() {
  const dir = serverDir();
  await readServerEnv(dir);
  await runCompose(dir, ["up", "-d"]);
  await waitUntilHealthy(dir);
}

export async function serverRestart() {
  const dir = serverDir();
  await readServerEnv(dir);
  await runCompose(dir, ["up", "-d"]);
  await runCompose(dir, ["restart", "server", "web"]);
  await waitUntilHealthy(dir);
}

export async function serverStop() {
  await runCompose(serverDir(), ["down"]);
}

export async function serverStatus() {
  const dir = serverDir();
  const env = await readServerEnv(dir);
  await composeIn(dir, ["ps"]);
  const answers = await waitForHealthy(healthUrl(env), { timeoutMs: 0 });
  console.log(
    answers ? `\nThe server answers at ${env.BETTER_AUTH_URL}` : "\nThe server does not answer.",
  );
}

export async function serverLogs(service: string | undefined, follow: boolean) {
  const args = ["logs", "--tail", "200"];

  if (follow) args.push("-f");

  if (service) args.push(service);

  await composeIn(serverDir(), args);
}

export async function serverUpgrade(release: string) {
  const dir = serverDir();
  const envPath = join(dir, ".env");
  await recordProject(dir);
  const existing = await readFile(envPath, "utf8").catch(() => undefined);

  if (existing === undefined) return false;

  await writeFile(join(dir, "docker-compose.yml"), compose);
  await writePrivateFile(
    envPath,
    setEnv(addMissingKeys(existing, envTemplate), { AVEN_VERSION: release }),
  );

  if (release === "latest") await runCompose(dir, ["pull"]);

  await runCompose(dir, ["up", "-d"]);
  await waitUntilHealthy(dir);
  return true;
}
