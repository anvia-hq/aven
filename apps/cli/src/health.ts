export async function isHealthyResponse(response: Response) {
  if (!response.ok) return false;

  try {
    const body: unknown = await response.json();
    return (
      typeof body === "object" &&
      body !== null &&
      "status" in body &&
      (body as { status?: unknown }).status === "ok"
    );
  } catch {
    return false;
  }
}

type FetchFn = (input: string, init?: RequestInit) => Promise<Response>;

export async function waitForHealthy(
  url: string,
  {
    timeoutMs = 90_000,
    intervalMs = 2_000,
    fetchFn = fetch as FetchFn,
    sleep = Bun.sleep,
  }: {
    timeoutMs?: number;
    intervalMs?: number;
    fetchFn?: FetchFn;
    sleep?: (ms: number) => Promise<void>;
  } = {},
) {
  const deadline = Date.now() + timeoutMs;
  while (true) {
    try {
      const response = await fetchFn(url, { signal: AbortSignal.timeout(3_000) });

      if (await isHealthyResponse(response)) return true;
    } catch {}

    if (Date.now() + intervalMs > deadline) return false;

    await sleep(intervalMs);
  }
}

export async function resolveControlPlaneUrl(
  rawUrl: string,
  fetchFn: FetchFn = fetch as FetchFn,
): Promise<{ url: string; adjusted: boolean } | undefined> {
  const base = rawUrl.replace(/\/+$/, "");

  if (await waitForHealthy(`${base}/health`, { timeoutMs: 0, fetchFn }))
    return { url: base, adjusted: false };

  if (!base.endsWith("/api")) {
    const withApi = `${base}/api`;

    if (await waitForHealthy(`${withApi}/health`, { timeoutMs: 0, fetchFn }))
      return { url: withApi, adjusted: true };
  }

  return undefined;
}

type Listen = (options: { hostname: string; port: number }) => { stop(close?: boolean): void };

const bindToProbe: Listen = ({ hostname, port }) =>
  Bun.listen({ hostname, port, socket: { data() {} } });

export function portIsFree(port: number, listen: Listen = bindToProbe) {
  for (const hostname of ["0.0.0.0", "127.0.0.1"]) {
    try {
      listen({ hostname, port }).stop(true);
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "EACCES") return false;
    }
  }
  return true;
}
