import { isRichToolOutput } from "@aven/agents/strict-tool-output";
import { asRecord } from "@aven/agents/values";

const MAX_TEXT_CHARS = 100_000;
const MAX_RESULT_BYTES = 8 * 1024 * 1024;

const sizeOf = (value: unknown) => new TextEncoder().encode(JSON.stringify(value)).byteLength;

const cutNote = (omitted: number) => `[… output cut (${omitted} chars omitted) …]\n`;

const refused = (bytes: number) =>
  new Error(
    `The tool's result was too long to keep (${bytes} bytes exceeds ${MAX_RESULT_BYTES} byte limit)`,
  );

function cutString(text: string) {
  if (text.length <= MAX_TEXT_CHARS) return text;

  const omitted = text.length - MAX_TEXT_CHARS;
  return `${cutNote(omitted)}${text.slice(omitted)}`;
}

function isBase64FilePart(value: unknown) {
  const entry = asRecord(value);

  if (entry.type !== "file") return false;

  const data = asRecord(entry.data);
  return data.type === "data" && typeof data.data === "string";
}

function boundNested(value: unknown): { value: unknown; changed: boolean } {
  if (typeof value === "string") {
    const cut = cutString(value);
    return { value: cut, changed: cut !== value };
  }

  if (Array.isArray(value)) {
    let changed = false;
    const next = value.map((item) => {
      if (isBase64FilePart(item)) return item;

      const bounded = boundNested(item);

      if (bounded.changed) changed = true;

      return bounded.value;
    });
    return { value: changed ? next : value, changed };
  }

  if (typeof value !== "object" || value === null || isRichToolOutput(value)) {
    return { value, changed: false };
  }

  const proto = Object.getPrototypeOf(value);

  if (proto !== Object.prototype && proto !== null) return { value, changed: false };

  const record = asRecord(value);
  const bounded = { ...record };
  let changed = false;

  for (const [key, entry] of Object.entries(bounded)) {
    if (typeof entry === "string") {
      if (entry.length <= MAX_TEXT_CHARS) continue;

      bounded[key] = cutString(entry);

      if (`${key}Truncated` in bounded) bounded[`${key}Truncated`] = true;

      changed = true;
      continue;
    }

    if (isBase64FilePart(entry)) continue;

    if (key === "data" && typeof bounded.type === "string" && bounded.type === "data") continue;

    const nested = boundNested(entry);

    if (nested.changed) {
      bounded[key] = nested.value;
      changed = true;
    }
  }

  return { value: changed ? bounded : value, changed };
}

export function boundResult<T>(result: T): T {
  if (typeof result === "string") {
    const cut = cutString(result);
    const bytes = sizeOf(cut);

    if (bytes > MAX_RESULT_BYTES) throw refused(bytes);

    return cut as T;
  }

  const { value: out } = boundNested(result);
  const bytes = sizeOf(out);

  if (bytes > MAX_RESULT_BYTES) throw refused(bytes);

  return out as T;
}
