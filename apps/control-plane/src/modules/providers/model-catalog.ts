import { catalogVendorOf } from "@aven/protocol/providers";

import type { ModelFacts } from "./types";
import type { Provider } from "@aven/protocol/types";

type Entry = {
  usable: boolean;
  deprecated: boolean;
  efforts: string[];
  contextWindow: number | null;
  maxOutputTokens: number | null;
  images: boolean | null;
  label: string | null;
};

const CATALOG_KEYS: Partial<Record<Provider, string>> = {
  gemini: "google",
  bedrock: "amazon-bedrock",
  vertex: "google-vertex",
};

const catalogId = (kind: Provider, id: string) =>
  kind === "vertex" ? id.replace(/^google\//, "") : id;

const DEFAULT_URL = "https://models.dev/api.json";
const TTL_MS = 24 * 60 * 60 * 1000;
const RETRY_MS = 5 * 60 * 1000;
const MAX_WINDOWS = 16_384;
const MAX_MODELS = 4096;

type Snapshot = {
  entries: Partial<Record<Provider, Map<string, Entry>>>;
  vendors: Map<string, Map<string, Entry>>;
  vendorsByHost: Map<string, string>;
  byCanonicalName: Map<string, Entry>;
  windows: Map<string, number[]>;
};

const CANONICAL_VENDORS = [
  "openai",
  "anthropic",
  "google",
  "deepseek",
  "xai",
  "mistral",
  "moonshotai",
  "alibaba",
  "zai",
  "meta",
] as const;

const VENDOR_ALIASES: Readonly<Record<string, string>> = {
  "x-ai": "xai",
  "z-ai": "zai",
  "meta-llama": "meta",
  google: "google",
};

const stripModelTag = (id: string) =>
  id.replace(/(:free|:latest|:beta|:extended|:thinking|@[^/]+)$/i, "");

const hostOfUrl = (value: string | undefined) => {
  if (!value) return null;

  try {
    return new URL(value).host;
  } catch {
    return null;
  }
};

const toModelFacts = (entry: Entry): ModelFacts => {
  const facts: ModelFacts = {
    effortLevels: entry.efforts.length > 0 ? entry.efforts : null,
    defaultEffort: null,
    contextWindow: entry.contextWindow,
    label: entry.label,
    supportsImages: entry.images,
  };

  if (entry.maxOutputTokens !== null) facts.maxOutputTokens = entry.maxOutputTokens;

  return facts;
};

type CatalogModel = {
  name?: string;
  tool_call?: boolean;
  modalities?: { input?: string[]; output?: string[] };
  status?: string;
  reasoning_options?: { type?: string; values?: string[] }[];
  limit?: { context?: number; output?: number };
};

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null;

const isUsable = (model: CatalogModel) =>
  model.tool_call === true && (model.modalities?.output ?? []).includes("text");

const effortsOf = (model: CatalogModel) =>
  (model.reasoning_options ?? []).flatMap((option) =>
    option.type === "effort" ? (option.values ?? []) : [],
  );

const contextWindowOf = (model: CatalogModel) => {
  const context = model.limit?.context;
  return typeof context === "number" && context > 0 ? context : null;
};

const maxOutputTokensOf = (model: CatalogModel) => {
  const output = model.limit?.output;
  return typeof output === "number" && output > 0 ? output : null;
};

const imagesOf = (model: CatalogModel) => {
  const input = model.modalities?.input;
  return Array.isArray(input) ? input.includes("image") : null;
};

const OPENAI_CHAT = /^(gpt-|o\d|chatgpt-)/;
const OPENAI_OTHER =
  /embedding|whisper|tts|audio|image|realtime|transcribe|moderation|search|dall-e|davinci|babbage|instruct/;

const BEDROCK_OTHER = /embed|rerank|image|video|speech|canvas|reel|sonic|stable-/i;
const GEMINI_CHAT = /^gemini-/;
const GEMINI_OTHER = /embedding|tts|image|live|audio|aqa|robotics|computer-use/;

export function looksLikeChatModel(kind: Provider, id: string) {
  if (kind === "anthropic") return id.startsWith("claude-");

  if (kind === "bedrock") return !BEDROCK_OTHER.test(id);

  if (kind === "vertex") return true;

  if (kind === "gemini") return GEMINI_CHAT.test(id) && !GEMINI_OTHER.test(id);

  if (kind === "azure") return true;

  if (kind === "openai") return OPENAI_CHAT.test(id) && !OPENAI_OTHER.test(id);

  return true;
}

const configuredUrl = () => process.env.MODEL_CATALOG_URL ?? DEFAULT_URL;

function commonWindow(values: number[] | undefined) {
  if (!values) return null;

  const counts = new Map<number, number>();
  for (const value of values) counts.set(value, (counts.get(value) ?? 0) + 1);
  return [...counts].sort((a, b) => b[1] - a[1] || b[0] - a[0])[0]?.[0] ?? null;
}

const frequentFirst = (a: [string, number[]], b: [string, number[]]) =>
  b[1].length - a[1].length || (a[0] < b[0] ? -1 : Number(a[0] > b[0]));

function boundedWindows(byName: Map<string, number[]>) {
  return new Map([...byName].sort(frequentFirst).slice(0, MAX_WINDOWS));
}

function entriesOf(models: Record<string, unknown>) {
  return new Map(
    Object.entries(models)
      .filter((entry): entry is [string, CatalogModel] => isRecord(entry[1]))
      .slice(0, MAX_MODELS)
      .map(([id, info]) => {
        return [
          id,
          {
            usable: isUsable(info),
            deprecated: info.status === "deprecated",
            efforts: effortsOf(info),
            contextWindow: contextWindowOf(info),
            maxOutputTokens: maxOutputTokensOf(info),
            images: imagesOf(info),
            label: typeof info.name === "string" && info.name.trim() ? info.name.trim() : null,
          },
        ];
      }),
  );
}

export function createModelCatalog(
  fetchFn: typeof fetch = fetch,
  now: () => number = Date.now,
  catalogUrl: () => string = configuredUrl,
) {
  let entries: Partial<Record<Provider, Map<string, Entry>>> | null = null;
  let vendors = new Map<string, Map<string, Entry>>();
  let vendorsByHost = new Map<string, string>();
  let byCanonicalName = new Map<string, Entry>();
  let windows = new Map<string, number[]>();
  let nextTry = 0;
  let loading: Promise<void> | null = null;

  async function readCatalog(url: string): Promise<Snapshot> {
    const res = await fetchFn(url, { signal: AbortSignal.timeout(8_000) });

    if (!res.ok) throw new Error(String(res.status));

    const json = (await res.json()) as Record<
      string,
      { api?: string; models?: Record<string, unknown> }
    >;
    const next: Partial<Record<Provider, Map<string, Entry>>> = {};
    for (const kind of ["openai", "anthropic", "gemini", "bedrock", "vertex", "azure"] as const) {
      next[kind] = entriesOf(json[CATALOG_KEYS[kind] ?? kind]?.models ?? {});
    }

    const byVendor = new Map<string, Map<string, Entry>>();
    const byHost = new Map<string, string>();
    const canonical = new Map<string, Entry>();
    const byName = new Map<string, number[]>();

    for (const [key, provider] of Object.entries(json)) {
      if (!isRecord(provider)) continue;

      const parsed = entriesOf(isRecord(provider.models) ? provider.models : {});
      byVendor.set(key, parsed);

      const host = typeof provider.api === "string" ? hostOfUrl(provider.api) : null;

      if (host && !byHost.has(host)) byHost.set(host, key);

      for (const [id, entry] of parsed) {
        if (entry.contextWindow !== null) {
          const name = stripModelTag(id).toLowerCase().split("/").pop() ?? id.toLowerCase();
          const seen = byName.get(name) ?? [];
          seen.push(entry.contextWindow);
          byName.set(name, seen);
        }
      }
    }

    for (const key of CANONICAL_VENDORS) {
      for (const [id, entry] of byVendor.get(key) ?? []) {
        if (entry.contextWindow === null) continue;

        const name = stripModelTag(id).toLowerCase().split("/").pop() ?? id.toLowerCase();

        if (!canonical.has(name)) canonical.set(name, entry);
      }
    }

    for (const [key, parsed] of byVendor) {
      if ((CANONICAL_VENDORS as readonly string[]).includes(key)) continue;

      for (const [id, entry] of parsed) {
        if (entry.contextWindow === null) continue;

        const name = stripModelTag(id).toLowerCase().split("/").pop() ?? id.toLowerCase();

        if (!canonical.has(name)) canonical.set(name, entry);
      }
    }

    return {
      entries: next,
      vendors: byVendor,
      vendorsByHost: byHost,
      byCanonicalName: canonical,
      windows: boundedWindows(byName),
    };
  }

  async function refresh() {
    try {
      const url = catalogUrl();
      const snapshot = url ? await readCatalog(url) : null;

      if (!snapshot) {
        nextTry = now() + RETRY_MS;
        return;
      }

      entries = snapshot.entries;
      vendors = snapshot.vendors;
      vendorsByHost = snapshot.vendorsByHost;
      byCanonicalName = snapshot.byCanonicalName;
      windows = snapshot.windows;
      nextTry = now() + TTL_MS;
    } catch {
      nextTry = now() + RETRY_MS;
    }
  }

  function startLoading() {
    if (loading) return loading;

    const shared = refresh().finally(() => {
      loading = null;
    });
    loading = shared;
    return shared;
  }

  async function current() {
    if (now() >= nextTry) {
      const pending = startLoading();

      if (!entries) await pending;
    }
  }

  async function lookup(kind: Provider) {
    await current();
    return entries?.[kind] ?? null;
  }

  async function lookupVendor(key: string) {
    await current();
    return vendors.get(key) ?? null;
  }

  return {
    async chatModels(kind: Provider, ids: string[]) {
      if (kind === "openai-compatible") return ids;

      const known = await lookup(kind);
      return ids.filter((id) => {
        const entry = known?.get(catalogId(kind, id));
        return entry ? entry.usable && !entry.deprecated : looksLikeChatModel(kind, id);
      });
    },
    async knownChatModels(kind: Provider) {
      const known = await lookup(kind);
      const ids: string[] = [];
      for (const [id, entry] of known ?? []) {
        if (entry.usable && !entry.deprecated) ids.push(id);
      }
      return ids;
    },
    async efforts(kind: Provider, id: string) {
      if (kind === "openai-compatible" || kind === "bedrock" || kind === "vertex") return null;

      const levels = (await lookup(kind))?.get(id)?.efforts;
      return levels?.length ? levels : null;
    },
    async contextWindow(kind: Provider, id: string) {
      if (kind === "openai-compatible") return null;

      const own = (await lookup(kind))?.get(catalogId(kind, id))?.contextWindow ?? null;

      if (own !== null || kind !== "azure") return own;

      return commonWindow(windows.get(id.toLowerCase()));
    },
    async maxOutputTokens(kind: Provider, id: string) {
      if (kind === "openai-compatible") return null;

      return (await lookup(kind))?.get(catalogId(kind, id))?.maxOutputTokens ?? null;
    },
    async label(kind: Provider, id: string) {
      if (kind === "openai-compatible") return null;

      return (await lookup(kind))?.get(catalogId(kind, id))?.label ?? null;
    },
    async seesImages(kind: Provider, id: string) {
      if (kind === "openai-compatible") return true;

      return (await lookup(kind))?.get(catalogId(kind, id))?.images ?? true;
    },
    async vendorForUrl(baseUrl: string): Promise<string | null> {
      const known = catalogVendorOf(baseUrl);

      if (known) return known;

      const host = hostOfUrl(baseUrl);

      if (!host) return null;

      await current();
      return vendorsByHost.get(host) ?? null;
    },
    async vendorModel(key: string, id: string): Promise<ModelFacts | null> {
      const map = await lookupVendor(key);

      if (!map) return null;

      const entry = map.get(id) ?? map.get(stripModelTag(id));
      return entry ? toModelFacts(entry) : null;
    },
    async modelByName(id: string): Promise<ModelFacts | null> {
      await current();
      const clean = stripModelTag(id);
      const slash = clean.indexOf("/");

      if (slash > 0) {
        const prefix = clean.slice(0, slash).toLowerCase();
        const rest = clean.slice(slash + 1);
        const mappedPrefix = VENDOR_ALIASES[prefix] ?? prefix;
        const prefixed =
          vendors.get(mappedPrefix)?.get(rest) ?? vendors.get("openrouter")?.get(clean);

        if (prefixed) return toModelFacts(prefixed);
      }

      const basename = clean.toLowerCase().split("/").pop() ?? clean.toLowerCase();
      const canonical = byCanonicalName.get(basename);

      if (canonical) return toModelFacts(canonical);

      const fallbackWindow = commonWindow(windows.get(basename));

      if (fallbackWindow === null) return null;

      return {
        effortLevels: null,
        defaultEffort: null,
        contextWindow: fallbackWindow,
        label: null,
        supportsImages: null,
      };
    },
    async canRun(kind: Provider, id: string) {
      if (kind === "openai-compatible") return true;

      const entry = (await lookup(kind))?.get(catalogId(kind, id));
      return entry ? entry.usable : looksLikeChatModel(kind, id);
    },
  };
}

export const modelCatalog = createModelCatalog();
