type ProxyEnv = Record<string, string | undefined>;

function stripBrackets(host: string) {
  return host.startsWith("[") && host.endsWith("]") ? host.slice(1, -1) : host;
}

function defaultPortFor(protocol: string) {
  return protocol === "wss:" || protocol === "https:" ? "443" : "80";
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

  for (const raw of noProxy.split(",")) {
    const entry = parseEntry(raw);

    if (!entry) continue;

    if (entry.host === "*") return true;

    if (entry.port && entry.port !== port) continue;

    const pattern = entry.host.startsWith(".") ? entry.host.slice(1) : entry.host;

    if (!pattern) continue;

    if (targetHost === pattern || targetHost.endsWith(`.${pattern}`)) return true;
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

  const noProxy = env.NO_PROXY ?? env.no_proxy ?? "";
  const port = parsed.port || defaultPortFor(parsed.protocol);

  if (noProxy && matchesNoProxy(parsed.hostname, port, noProxy)) return undefined;

  const secure = parsed.protocol === "wss:" || parsed.protocol === "https:";
  const candidate = secure
    ? (env.HTTPS_PROXY ?? env.https_proxy ?? env.HTTP_PROXY ?? env.http_proxy)
    : (env.HTTP_PROXY ?? env.http_proxy);
  const trimmed = candidate?.trim();

  return trimmed || undefined;
}
