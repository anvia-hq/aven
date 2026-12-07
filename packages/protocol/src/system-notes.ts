const NOTE = /^\[(process|fork|continued|compaction|notice|drain)\] ([^\n]+)/;

const LEGACY_HAND_OFF_PREFIX = "This is an automatic notice from Aven, not from the person:";

const LEGACY_DRAIN_PREFIXES = [
  "This sandbox reached its maximum continuous runtime limit and is stopping.",
  "This workspace reached its cloud sandbox spend limit and the sandbox is stopping.",
  "This sandbox provider is being drained and the sandbox is stopping.",
] as const;

type SystemNoteKind = "process" | "fork" | "continued" | "compaction" | "notice" | "drain";

const firstLine = (text: string) => {
  const lineEnd = text.indexOf("\n");
  return (lineEnd === -1 ? text : text.slice(0, lineEnd)).trim();
};

export function systemNoteOf(text: string): { kind: SystemNoteKind; line: string } | null {
  const trimmed = text.trimStart();
  const found = NOTE.exec(trimmed);

  if (found) {
    return { kind: found[1] as SystemNoteKind, line: found[2]!.trim() };
  }

  if (trimmed.startsWith(LEGACY_HAND_OFF_PREFIX)) {
    return { kind: "notice", line: firstLine(trimmed) };
  }

  if (LEGACY_DRAIN_PREFIXES.some((prefix) => trimmed.startsWith(prefix))) {
    return { kind: "drain", line: firstLine(trimmed) };
  }

  return null;
}

export function isHiddenSystemNote(kind: SystemNoteKind): boolean {
  return kind === "process" || kind === "fork" || kind === "notice" || kind === "drain";
}
