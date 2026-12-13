const clears = new Set<() => void>();

const UNSIGNED = "unsigned";

const USER_STORAGE_KEYS = [
  "aven.git-center.views",
  "aven.new-thread.project",
  "aven.new-thread.runtime",
  "aven.secret-scope",
  "aven.runtimes.updating",
  "aven.model-selection",
  "aven.model-selection.threads",
  "aven.threads.unread",
  "aven.split-pairs",
  "aven.diff-scope",
  "aven.preview-port",
] as const;

const USER_STORAGE_PREFIXES = [
  "aven.thread.",
  "react-resizable-panels:aven.thread.",
  "aven.files.",
  "aven.actions.favorites.",
] as const;

function removeStored(key: string) {
  try {
    localStorage.removeItem(key);
  } catch {}
}

function storedKeys(): string[] {
  try {
    const keys: string[] = [];
    for (let at = 0; at < localStorage.length; at += 1) {
      const key = localStorage.key(at);

      if (key !== null) keys.push(key);
    }
    return keys;
  } catch {
    return [];
  }
}

export function registerUserState(clear: () => void) {
  clears.add(clear);
}

export function clearUserState() {
  forgetStoredKeys(USER_STORAGE_KEYS);

  for (const prefix of USER_STORAGE_PREFIXES) forgetStoredKeysStartingWith(prefix);

  for (const clear of clears) {
    try {
      clear();
    } catch {}
  }
}

export function accountKey(account: string | null, key: string) {
  return `${account ?? UNSIGNED}\0${key}`;
}

export function forgetStoredKeys(keys: readonly string[]) {
  for (const key of keys) removeStored(key);
}

export function forgetStoredKeysStartingWith(prefix: string) {
  for (const key of storedKeys()) if (key.startsWith(prefix)) removeStored(key);
}
