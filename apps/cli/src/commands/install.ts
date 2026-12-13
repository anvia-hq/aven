import { readFile } from "node:fs/promises";
import { join } from "node:path";

import { stringFlag } from "../args";
import { readEnvFile } from "../env-file";
import { serverDir } from "../home";
import { exec } from "../process";
import { runnerInstall } from "./runner";
import { apiBaseUrl, isExposed } from "../server-plan";
import { serverInstall } from "./server";
import { finish } from "./update";
import type { Args } from "../types";

const SERVER_CONFIG_FLAGS = [
  "domain",
  "bind",
  "port",
  "https-port",
  "api-port",
  "origin",
  "owner-email",
  "release",
] as const;

export function hasServerConfigFlags(args: Args) {
  return SERVER_CONFIG_FLAGS.some((flag) => stringFlag(args, flag) !== undefined);
}

export async function install(args: Args) {
  if (args.flags.runner) return runnerInstall(args);

  const installed = await readFile(join(serverDir(), ".env")).then(
    () => true,
    () => false,
  );

  if (installed) {
    if (hasServerConfigFlags(args)) {
      console.log("Aven is already installed here; updating its configuration.");
      const before = await readEnvFile(join(serverDir(), ".env"));
      await serverInstall(args);
      const after = await readEnvFile(join(serverDir(), ".env"));

      if (
        after &&
        before?.AVEN_API_PORT !== after.AVEN_API_PORT &&
        after.AVEN_LOCAL_RUNNER === "host" &&
        after.AVEN_LOCAL_RUNNER_TOKEN
      ) {
        await runnerInstall({
          positionals: [],
          flags: { url: apiBaseUrl(after), token: after.AVEN_LOCAL_RUNNER_TOKEN },
        });
      }

      return;
    }

    console.log("Aven is already installed here; bringing it up to date.");
    return finish();
  }

  let installArgs = args;

  if (stringFlag(args, "owner-email") === undefined && process.stdin.isTTY) {
    const needed = isExposed({
      domain: stringFlag(args, "domain"),
      bind: stringFlag(args, "bind"),
    });
    const answer = prompt(
      needed
        ? "Your email, to be the platform owner (the only one who can register at first):"
        : "Your email, to be the platform owner who can close sign-ups (Enter to skip):",
    );

    if (answer?.trim()) {
      installArgs = {
        positionals: args.positionals,
        flags: { ...args.flags, "owner-email": answer.trim() },
      };
    }
  }

  await serverInstall(installArgs);

  const env = (await readEnvFile(join(serverDir(), ".env"))) ?? {};

  if (!args.flags["no-runner"] && env.AVEN_LOCAL_RUNNER === "host" && env.AVEN_LOCAL_RUNNER_TOKEN) {
    console.log("\nSetting up this machine as the server's runner...");
    const runnerArgs: Args = {
      positionals: [],
      flags: {
        ...installArgs.flags,
        url: apiBaseUrl(env),
        token: env.AVEN_LOCAL_RUNNER_TOKEN,
      },
    };
    await runnerInstall(runnerArgs);
  }

  console.log(
    `\nAven is ready: ${env.BETTER_AUTH_URL}\nCreate your account there, add an AI provider in Settings, and start a thread.`,
  );

  if (env.AVEN_BIND === "127.0.0.1")
    console.log(
      `Only this machine can open it. To let others in, run: aven install --domain <host> --owner-email <email> (or set AVEN_BIND in ${join(serverDir(), ".env")} and run: aven restart)`,
    );

  if (process.env.AVEN_PATH_HINT) console.log(`\n${process.env.AVEN_PATH_HINT}`);

  if (!args.flags["no-open"] && env.BETTER_AUTH_URL && canOpenBrowser())
    await openBrowser(env.BETTER_AUTH_URL);
}

function canOpenBrowser() {
  if (process.platform === "darwin") return true;

  return Boolean(process.env.DISPLAY || process.env.WAYLAND_DISPLAY);
}

async function openBrowser(url: string) {
  await exec([process.platform === "darwin" ? "open" : "xdg-open", url]);
}
