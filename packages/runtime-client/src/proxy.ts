type ProxyEnv = Record<string, string | undefined>;

const TARGET_PROTOCOLS = new Set(["ws:", "wss:", "http:", "https:"]);

const PROXY_PROTOCOLS = new Set(["http:", "https:"]);

const IPV4_LITERAL = /^\d{1,3}(\.\d{1,3}){3}$/;

function stripBrackets(host: string) {
  return host.startsWith("[") && host.endsWith("]") ? host.slice(1, -1) : host;
}

function defaultPortFor(protocol: string) {
  return protocol === "wss:" || protocol === "https:" ? "443" : "80";
}

function firstNonEmpty(env: ProxyEnv, keys: readonly string[]) {
  for (const key of keys) {
    const value = env[key]?.trim();

    if (value) return value;
  }

  return "";
}

function validProxyUrl(raw: string) {
  try {
    const parsed = new URL(raw);

    return PROXY_PROTOCOLS.has(parsed.protocol) ? raw : undefined;
  } catch {
    return undefined;
  }
}

function parseEntry(raw: string) {
  const trimmed = raw.trim().toLowerCase();

  if (!trimmed) return null;

  if (trimmed === "*") return { host: "*", port: "" };

  if (trimmed.startsWith("[")) {
    const close = trimmed.indexOf("]");

    if (close === -1) return { host: trimmed, port: "" };

    const host = trimmed.slice(1, close);
    const rest = trimmed.slice(close + 1);
    const port = rest.startsWith(":") ? rest.slice(1) : "";
    return { host, port };
  }

  const colon = trimmed.lastIndexOf(":");

  if (colon !== -1 && trimmed.indexOf(":") === colon) {
    return { host: trimmed.slice(0, colon), port: trimmed.slice(colon + 1) };
  }

  return { host: trimmed, port: "" };
}

function matchesNoProxy(hostname: string, port: string, noProxy: string) {
  const targetHost = stripBrackets(hostname).toLowerCase();
  const targetIsIp = IPV4_LITERAL.test(targetHost) || targetHost.includes(":");

  for (const raw of noProxy.split(",")) {
    const entry = parseEntry(raw);

    if (!entry) continue;

    if (entry.host === "*") return true;

    if (entry.port && entry.port !== port) continue;

    let pattern = entry.host;

    if (pattern.startsWith("*.")) pattern = pattern.slice(2);
    else if (pattern.startsWith(".")) pattern = pattern.slice(1);

    if (!pattern) continue;

    if (targetHost === pattern) return true;

    if (!targetIsIp && targetHost.endsWith(`.${pattern}`)) return true;
  }

  return false;
}

export function resolveWebSocketProxy(
  rawUrl: string,
  env: ProxyEnv = process.env,
): string | undefined {
  let parsed: URL;

  try {
    parsed = new URL(rawUrl);
  } catch {
    return undefined;
  }

  if (!TARGET_PROTOCOLS.has(parsed.protocol)) return undefined;

  const noProxy = firstNonEmpty(env, ["NO_PROXY", "no_proxy"]);
  const port = parsed.port || defaultPortFor(parsed.protocol);

  if (noProxy && matchesNoProxy(parsed.hostname, port, noProxy)) return undefined;

  const secure = parsed.protocol === "wss:" || parsed.protocol === "https:";
  const keys = secure
    ? (["HTTPS_PROXY", "https_proxy", "HTTP_PROXY", "http_proxy"] as const)
    : (["HTTP_PROXY", "http_proxy"] as const);

  for (const key of keys) {
    const value = env[key]?.trim();

    if (!value) continue;

    const valid = validProxyUrl(value);

    if (valid) return valid;
  }

  return undefined;
}
