import { describe, expect, test } from "bun:test";

import { parseArgs } from "./args";
import { hasServerConfigFlags } from "./commands/install";
import { folders, logSliceFrom } from "./commands/runner";
import { runCli } from "./main";
import { formatServiceCommandError } from "./service-manager";
import { version } from "./version";

describe("runCli", () => {
  test("prints version for --version, -v, and version", async () => {
    for (const argv of [["--version"], ["-v"], ["version"]]) {
      const lines: string[] = [];
      await runCli(argv, (line) => lines.push(line));
      expect(lines).toEqual([version]);
    }
  });

  test("prints usage for --help, -h, help, and no arguments", async () => {
    for (const argv of [["--help"], ["-h"], ["help"], []]) {
      const lines: string[] = [];
      await runCli(argv, (line) => lines.push(line));
      expect(lines[0]).toContain("Usage: aven <command>");
    }
  });
});

describe("runner helpers", () => {
  test("folders rejects relative paths instead of silently resolving them", () => {
    expect(() => folders("relative/path")).toThrow("--dir needs absolute folders");
    expect(folders("/tmp/a:/tmp/b")).toEqual(["/tmp/a", "/tmp/b"]);
  });

  test("logSliceFrom slices by byte offset even with multi-byte UTF-8 prefixes", () => {
    const prefix = Buffer.from("🚀 started\n", "utf8");
    const suffix = Buffer.from("runtime connected to http://localhost:8000\n", "utf8");
    const combined = Buffer.concat([prefix, suffix]);
    expect(logSliceFrom(combined, prefix.length)).toBe(
      "runtime connected to http://localhost:8000\n",
    );
  });
});

describe("install flag detection", () => {
  test("detects server configuration flags so re-running aven install applies them", () => {
    expect(hasServerConfigFlags(parseArgs(["install"], ["domain", "bind", "owner-email"]))).toBe(
      false,
    );
    expect(
      hasServerConfigFlags(
        parseArgs(["install", "--domain", "aven.example.com"], ["domain", "bind", "owner-email"]),
      ),
    ).toBe(true);
    expect(
      hasServerConfigFlags(
        parseArgs(["install", "--bind", "100.64.0.7"], ["domain", "bind", "owner-email"]),
      ),
    ).toBe(true);
  });
});

describe("service command error formatting", () => {
  test("translates both older and systemd 254+ user bus failures into actionable guidance", () => {
    for (const out of [
      "Failed to connect to bus: No medium found",
      "Failed to connect to user scope bus via local transport: $DBUS_SESSION_BUS_ADDRESS and $XDG_RUNTIME_DIR not defined",
      "System has not been booted with systemd as init system",
    ]) {
      const message = formatServiceCommandError(["systemctl", "--user", "daemon-reload"], out);
      expect(message).toContain("Could not talk to systemd --user");
      expect(message).toContain("aven runner run");
    }

    expect(formatServiceCommandError(["launchctl", "bootstrap"], "permission denied")).toBe(
      "launchctl bootstrap failed: permission denied",
    );
  });
});
