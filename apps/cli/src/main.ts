import { parseArgs } from "./args";
import { CliExitError } from "./exit-error";
import {
  serverInstall,
  serverLogs,
  serverRestart,
  serverStart,
  serverStatus,
  serverStop,
} from "./commands/server";
import {
  runnerInstall,
  runnerLogs,
  runnerRestart,
  runnerRun,
  runnerStart,
  runnerStatus,
  runnerStop,
  runnerUninstall,
} from "./commands/runner";
import { doctor } from "./commands/doctor";
import { install } from "./commands/install";
import { proxyCommand } from "./commands/proxy";
import { uninstall } from "./commands/uninstall";
import { update } from "./commands/update";
import { version } from "./version";
import type { Args } from "./types";

const usage = `aven ${version}

Usage: aven <command>

Everything:
  install [--domain D] [--port N] [--bind ADDRESS] [--origin URL] [--owner-email E] [--no-runner] [--no-open]
              Install the server and a runner on this machine and open it
              (re-run with flags to update an existing server's config)
  install --runner --url <address> --token <token> [--dir <folder[:folder]>]
              Install only a runner, for a server somewhere else
  doctor      Check Docker, git, the server and the runner
  uninstall [--purge --yes]
              Remove the runner service and the server; --purge also deletes the
              database and ~/.aven

Server:
  server install [--domain D] [--port N] [--bind ADDRESS] [--origin URL]
                 [--release X]
              Install and start the server (Postgres, API and web) in ~/.aven/server
  start       Start the server
  stop        Stop it; the database is kept
  restart     Restart the server, applying changes to .env
  status      Show what runs and whether it answers
  logs [service] [--follow]

Runner (this machine hosts sandboxes for a server):
  runner install --url <address> --token <token> [--dir <folder[:folder]>]
              Work on this machine in the folders given (its home by default)
              Install this machine as a runner and start it as a service
  runner start | stop | restart | status | uninstall
  runner logs [--follow]
  runner run  Run in the foreground (what the service runs)

Other:
  proxy --port N --web N [--api N] [--route /prefix=N,...] [--origin URL] [--bind ADDRESS]
              Serve a frontend and API behind one local port for the Browser panel
  update [--release X]
              Update aven, the server and the runner on this machine
  version     Print the version
  help        Print this help
`;

const follows = (args: Args) => Boolean(args.flags.follow || args.flags.f);

export async function runCli(argv: string[], log: (text: string) => void = console.log) {
  const args = parseArgs(argv, [
    "port",
    "https-port",
    "api-port",
    "web",
    "api",
    "route",
    "domain",
    "origin",
    "release",
    "url",
    "token",
    "dir",
    "owner-email",
    "bind",
  ]);
  const [command, sub] = args.positionals;

  if (args.flags.version || args.flags.v) {
    log(version);
    return;
  }

  if (args.flags.help || args.flags.h) {
    log(usage);
    return;
  }

  switch (command) {
    case "version":
      log(version);
      return;
    case undefined:
    case "help":
      log(usage);
      return;
    case "server":
      if (sub === "install") return serverInstall(args);

      if (sub === undefined || sub === "start") return serverStart();

      if (sub === "restart") return serverRestart();

      if (sub === "stop") return serverStop();

      if (sub === "status") return serverStatus();

      if (sub === "logs") return serverLogs(args.positionals[2], follows(args));

      throw new Error(`Unknown command "server ${sub}".\n\n${usage}`);
    case "runner":
      if (sub === "install") return runnerInstall(args);

      if (sub === "run") return runnerRun();

      if (sub === "start") return runnerStart();

      if (sub === "stop") return runnerStop();

      if (sub === "restart") return runnerRestart();

      if (sub === "status" || sub === undefined) return runnerStatus();

      if (sub === "logs") return runnerLogs(follows(args));

      if (sub === "uninstall") return runnerUninstall();

      throw new Error(`Unknown command "runner ${sub}".\n\n${usage}`);
    case "install":
      return install(args);
    case "doctor":
      return doctor();
    case "uninstall":
      return uninstall(args);
    case "proxy":
      return proxyCommand(args, log);
    case "update":
      return update(args);
    case "start":
      return serverStart();
    case "restart":
      return serverRestart();
    case "stop":
      return serverStop();
    case "status":
      return serverStatus();
    case "logs":
      return serverLogs(sub, follows(args));
    default:
      throw new Error(`Unknown command "${command}".\n\n${usage}`);
  }
}

if (import.meta.main) {
  try {
    await runCli(process.argv.slice(2));
  } catch (error) {
    if (error instanceof CliExitError) {
      if (error.message) console.error(error.message);

      process.exit(error.code);
    }

    console.error(error instanceof Error ? error.message : String(error));
    process.exit(1);
  }
}
