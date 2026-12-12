import type { RunThreadInfo } from "@aven/protocol/types";

const clean = (text: string) =>
  text.replaceAll("</session_context>", "").replace(/\s+/g, " ").trim();

function formatTime(now: Date, timezone?: string) {
  if (!timezone) return now.toISOString();

  try {
    const formatted = new Intl.DateTimeFormat("en-CA", {
      timeZone: timezone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      hour12: false,
      timeZoneName: "short",
    }).format(now);
    return `${formatted} (${timezone})`;
  } catch {
    return `${now.toISOString()} (${timezone})`;
  }
}

export function sessionContextInstructions(
  thread: RunThreadInfo,
  runtime?: {
    platform?: string;
    arch?: string;
    now?: Date;
    runningProcesses?: readonly { id: string; command: string }[];
  },
) {
  const lines: string[] = [];
  const now = runtime?.now ?? new Date();
  lines.push(`Current time: ${formatTime(now, thread.timezone)}`);

  if (runtime?.platform || runtime?.arch) {
    lines.push(`Environment: ${[runtime.platform, runtime.arch].filter(Boolean).join(" / ")}`);
  }

  if (thread.repository) {
    const base = thread.defaultBranch ? ` (default branch: ${clean(thread.defaultBranch)})` : "";
    lines.push(`Repository: ${clean(thread.repository)}${base}`);
  }

  if (thread.branch) lines.push(`Thread branch: ${clean(thread.branch)}`);

  if (thread.title) lines.push(`Thread: ${clean(thread.title)} (${thread.id})`);

  if (thread.pullRequests?.length) {
    const prs = thread.pullRequests
      .map((pr) => `#${pr.number} [${pr.state}] "${clean(pr.title)}" (${pr.url})`)
      .join("; ");
    lines.push(`Linked PRs: ${prs}`);
  }

  if (thread.lastError) {
    lines.push(`Previous run error: ${clean(thread.lastError).slice(0, 500)}`);
  }

  if (thread.multiplayer) {
    const who = thread.multiplayer.participants.map(clean).join(", ");
    const driver = thread.multiplayer.driver
      ? `; current turn from driver ${clean(thread.multiplayer.driver)}`
      : "";
    lines.push(`Multiplayer thread (participants: ${who}${driver})`);
  }

  if (thread.liveForks?.length) {
    const forks = thread.liveForks.map((fork) => `"${clean(fork.title)}" (${fork.id})`).join(", ");
    lines.push(`Active forks: ${forks}`);
  }

  if (runtime?.runningProcesses?.length) {
    const procs = runtime.runningProcesses
      .map((proc) => `${proc.id} (${clean(proc.command).slice(0, 80)})`)
      .join(", ");
    lines.push(`Running background processes: ${procs}`);
  }

  if (thread.sandboxLimits) {
    const parts: string[] = [];

    if (thread.sandboxLimits.vcpus) parts.push(`${thread.sandboxLimits.vcpus} vCPU`);

    if (thread.sandboxLimits.memoryMib) parts.push(`${thread.sandboxLimits.memoryMib} MiB RAM`);

    if (thread.sandboxLimits.diskMib) parts.push(`${thread.sandboxLimits.diskMib} MiB disk`);

    if (thread.sandboxLimits.expiresAt) parts.push(`expires ${thread.sandboxLimits.expiresAt}`);

    if (parts.length > 0) lines.push(`Sandbox limits: ${parts.join(", ")}`);
  }

  if (lines.length === 0) return "";

  return ["<session_context>", ...lines.map((line) => `- ${line}`), "</session_context>"].join(
    "\n",
  );
}
