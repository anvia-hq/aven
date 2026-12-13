export const DEFAULT_BRANCH_PREFIX = "aven";

export const BRANCH_PREFIX_MAX = 40;

const VALID_PREFIX_SEGMENT = /^[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?$/;

export function normalizeBranchPrefix(raw: string | null | undefined): string | null {
  if (typeof raw !== "string") return null;

  const trimmed = raw.trim().replace(/^\/+|\/+$/g, "");
  return trimmed.length > 0 ? trimmed : null;
}

export function parseBranchPrefix(raw: string): string | null {
  const normalized = normalizeBranchPrefix(raw);

  if (normalized === null) return null;

  if (
    normalized.length > BRANCH_PREFIX_MAX ||
    normalized.includes("..") ||
    normalized.includes("//") ||
    normalized.includes("@{")
  ) {
    return null;
  }

  const segments = normalized.split("/");

  for (const segment of segments) {
    if (!VALID_PREFIX_SEGMENT.test(segment) || segment.toLowerCase().endsWith(".lock")) {
      return null;
    }
  }

  return normalized;
}

export function threadBranch(threadId: string, prefix?: string | null) {
  const safe =
    (typeof prefix === "string" ? parseBranchPrefix(prefix) : null) ?? DEFAULT_BRANCH_PREFIX;
  return `${safe}/${threadId.slice(0, 8)}`;
}
