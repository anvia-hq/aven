import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { afterEach, beforeEach, expect, test } from "bun:test";

import compose from "../../../deploy/docker-compose.yml" with { type: "text" };
import { diagnose } from "./commands/doctor";
import { pendingUpdateFile, writePendingUpdate } from "./pending-update";
import { launchdPlist } from "./service-files";
import { serviceFile } from "./service-unit";
import type { ServiceDefinition } from "./types";

const names = { launchdLabel: "dev.anvia.aven-runner", systemdUnit: "aven-runner" };

let home: string;
let unitHome: string;
let aven: string;
beforeEach(async () => {
  home = await mkdtemp(join(tmpdir(), "aven-doctor-"));
  unitHome = join(home, "user-home");
  aven = join(home, "bin", "aven");
});
afterEach(() => rm(home, { recursive: true, force: true }));

async function write(path: string, text: string) {
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, text);
}

function definition(command: string): ServiceDefinition {
  return {
    label: names.launchdLabel,
    command: [command, "runner", "run"],
    env: { PATH: "/usr/local/bin:/usr/bin", HOME: home },
    logFile: join(home, "logs", "runner.log"),
  };
}

async function writeUnit(command: string) {
  await write(serviceFile("darwin", names, unitHome)!, launchdPlist(definition(command)));
}

async function runnerEnv() {
  await write(
    join(home, "runner.env"),
    `AVEN_URL=http://localhost:2837\nAVEN_RUNTIME_TOKEN=avrt_x\nAVEN_DIRS=${home}\n`,
  );
}

const doctor = () =>
  diagnose({
    home,
    unitHome,
    binary: "0.3.0",
    execPath: aven,
    platform: "darwin",
    checkDocker: () => Promise.resolve(undefined),
    checkGit: () => Promise.resolve("git version 2.50.0"),
    checkHealth: () => Promise.resolve(false),
  });

const report = (checks: Awaited<ReturnType<typeof diagnose>>, name: string) =>
  checks.find((check) => check.name === name);

test("warns about an update that did not finish, and the server and compose file it left", async () => {
  await write(join(home, "server", ".env"), "AVEN_VERSION=0.2.0\nAVEN_API_PORT=2837\n");
  await write(join(home, "server", "docker-compose.yml"), "services: {}\n");
  await writePendingUpdate(pendingUpdateFile(home), {
    from: "0.2.0",
    to: "0.3.0",
    binary: aven,
    at: "2025-01-01T00:00:00.000Z",
  });

  const checks = await doctor();

  const update = report(checks, "update");
  expect(update?.ok).toBe(false);
  expect(update?.warn).toBe(true);
  expect(update?.detail).toContain("0.3.0");
  expect(update?.detail).toContain("aven update");

  const release = report(checks, "server release");
  expect(release?.ok).toBe(false);
  expect(release?.warn).toBe(true);
  expect(release?.detail).toContain("0.2.0");
  expect(release?.detail).toContain("0.3.0");

  const stale = report(checks, "compose file");
  expect(stale?.ok).toBe(false);
  expect(stale?.warn).toBe(true);
  expect(stale?.detail).toContain("aven update");
});

test("says nothing about an update when none is pending and the server matches", async () => {
  await write(join(home, "server", ".env"), "AVEN_VERSION=0.3.0\nAVEN_API_PORT=2837\n");
  await write(join(home, "server", "docker-compose.yml"), compose);

  const checks = await doctor();

  expect(report(checks, "update")).toBeUndefined();
  expect(report(checks, "server release")).toMatchObject({ ok: true });
  expect(report(checks, "compose file")).toMatchObject({ ok: true });
});

test("warns when the runner service runs another aven, and passes for this one", async () => {
  await runnerEnv();
  await write(join(home, "old", "aven"), "#!/bin/sh\n");
  await writeUnit(join(home, "old", "aven"));

  const other = report(await doctor(), "runner unit");
  expect(other?.ok).toBe(false);
  expect(other?.warn).toBe(true);
  expect(other?.detail).toContain("aven runner install");
  expect(other?.detail).toContain(`${join(home, "old", "aven")}, not this aven at ${aven}`);

  await write(aven, "#!/bin/sh\n");
  await writeUnit(aven);

  const matching = report(await doctor(), "runner unit");
  expect(matching?.ok).toBe(true);
  expect(matching?.warn).toBeFalsy();
  expect(matching?.detail).toContain(aven);
});

test("checks external HTTPS reachability when a domain is configured and local server answers", async () => {
  await write(
    join(home, "server", ".env"),
    [
      "AVEN_VERSION=0.3.0",
      "AVEN_API_PORT=2837",
      "AVEN_BIND=0.0.0.0",
      "AVEN_PORT=80",
      "AVEN_HTTPS_PORT=443",
      "AVEN_SITE_ADDRESS=aven.example.com",
      "BETTER_AUTH_URL=https://aven.example.com",
    ].join("\n"),
  );
  await write(join(home, "server", "docker-compose.yml"), compose);

  const down = await doctor();
  expect(report(down, "https")).toBeUndefined();

  const probed: string[] = [];
  const failing = await diagnose({
    home,
    unitHome,
    binary: "0.3.0",
    execPath: aven,
    platform: "darwin",
    checkDocker: () => Promise.resolve(undefined),
    checkGit: () => Promise.resolve("git version 2.50.0"),
    checkHealth: async (url) => {
      probed.push(url);
      return url === "http://localhost:2837/health";
    },
  });
  expect(probed).toEqual(["http://localhost:2837/health", "https://aven.example.com/api/health"]);
  const httpsWarn = report(failing, "https");
  expect(httpsWarn?.ok).toBe(false);
  expect(httpsWarn?.warn).toBe(true);
  expect(httpsWarn?.detail).toContain("aven.example.com");

  const passing = await diagnose({
    home,
    unitHome,
    binary: "0.3.0",
    execPath: aven,
    platform: "darwin",
    checkDocker: () => Promise.resolve(undefined),
    checkGit: () => Promise.resolve("git version 2.50.0"),
    checkHealth: () => Promise.resolve(true),
  });
  const httpsOk = report(passing, "https");
  expect(httpsOk?.ok).toBe(true);

  await write(
    join(home, "server", ".env"),
    [
      "AVEN_VERSION=0.3.0",
      "AVEN_API_PORT=2837",
      "AVEN_BIND=0.0.0.0",
      "AVEN_PORT=80",
      "AVEN_HTTPS_PORT=443",
      "AVEN_SITE_ADDRESS=aven.example.com",
      "BETTER_AUTH_URL=http://aven.example.com",
    ].join("\n"),
  );
  const wrongScheme = await diagnose({
    home,
    unitHome,
    binary: "0.3.0",
    execPath: aven,
    platform: "darwin",
    checkDocker: () => Promise.resolve(undefined),
    checkGit: () => Promise.resolve("git version 2.50.0"),
    checkHealth: () => Promise.resolve(true),
  });
  expect(report(wrongScheme, "https")).toMatchObject({
    ok: false,
    warn: true,
    detail: "BETTER_AUTH_URL is http://aven.example.com instead of https://aven.example.com",
  });
});
