import Foundation

/// Synthetic patches for the demo threads, as `git diff` writes them.
enum MockDiffs {
    static func patch(for sessionId: String, scope: DiffScope) -> String {
        switch sessionId {
        case MockFixtures.SessionID.rateLimiter:
            scope == .turn ? limiter : limiter + limiterDocs
        case MockFixtures.SessionID.authRefresh:
            scope == .unshipped ? "" : authRefresh
        case MockFixtures.SessionID.landingCopy:
            scope == .unshipped ? landingCopy : ""
        case MockFixtures.SessionID.webFetch, MockFixtures.SessionID.webFetchRetry:
            scope == .unshipped ? limiter : ""
        default:
            ""
        }
    }

    private static let landingCopy = """
        diff --git a/content/landing.md b/content/landing.md
        --- a/content/landing.md
        +++ b/content/landing.md
        @@ -1 +1 @@
        -Build software faster.
        +Keep your projects moving with Aven.

        """

    private static let limiter = """
        diff --git a/src/tools/fetch.ts b/src/tools/fetch.ts
        index 3f2a1c4..8be9d07 100644
        --- a/src/tools/fetch.ts
        +++ b/src/tools/fetch.ts
        @@ -1,6 +1,8 @@
         import { z } from "zod";
        +import { TokenBucket } from "./token-bucket";

         const DEFAULT_TIMEOUT_MS = 15_000;
        +const buckets = new Map<string, TokenBucket>();

         export async function fetchPage(url: string) {
           const host = new URL(url).host;
        @@ -14,7 +16,10 @@ export async function fetchPage(url: string) {
        -  const response = await fetch(url, { signal: AbortSignal.timeout(DEFAULT_TIMEOUT_MS) });
        +  const bucket = buckets.get(host) ?? new TokenBucket({ perMinute: 10 });
        +  buckets.set(host, bucket);
        +  await bucket.take();
        +  const response = await fetch(url, { signal: AbortSignal.timeout(DEFAULT_TIMEOUT_MS) });
           if (!response.ok) throw new Error(`Fetch failed: ${response.status}`);
           return response.text();
         }
        diff --git a/src/tools/token-bucket.ts b/src/tools/token-bucket.ts
        new file mode 100644
        index 0000000..5d1e2aa
        --- /dev/null
        +++ b/src/tools/token-bucket.ts
        @@ -0,0 +1,12 @@
        +export class TokenBucket {
        +  private tokens: number;
        +  private last = Date.now();
        +  constructor(private readonly options: { perMinute: number }) {
        +    this.tokens = options.perMinute;
        +  }
        +  async take() {
        +    const refill = ((Date.now() - this.last) / 60_000) * this.options.perMinute;
        +    this.tokens = Math.min(this.options.perMinute, this.tokens + refill);
        +    this.last = Date.now();
        +  }
        +}

        """

    private static let limiterDocs = """
        diff --git a/docs/tools.md b/docs/tools.md
        index 77aa210..90bc311 100644
        --- a/docs/tools.md
        +++ b/docs/tools.md
        @@ -3,3 +3,4 @@
         ## Web fetch

        -Fetches a page.
        +Fetches a page. Each host gets 10 requests a minute by default.
        +Set `WEB_FETCH_PER_MINUTE` to change it.
        diff --git a/assets/limiter.png b/assets/limiter.png
        index 1a2b3c4..5d6e7f8 100644
        Binary files a/assets/limiter.png and b/assets/limiter.png differ

        """

    private static let authRefresh = """
        diff --git a/src/auth/refresh.ts b/src/auth/refresh.ts
        index 4c4d0e1..a1b2c3d 100644
        --- a/src/auth/refresh.ts
        +++ b/src/auth/refresh.ts
        @@ -21,6 +21,7 @@ export async function refreshToken(session: Session) {
           const next = await provider.refresh(session.refreshToken);
        -  session.accessToken = next.accessToken;
        +  session.accessToken = next.accessToken;
        +  session.refreshToken = next.refreshToken ?? session.refreshToken;
           return session;
         }
        diff --git a/src/auth/old-refresh.ts b/src/auth/legacy-refresh.ts
        similarity index 100%
        rename from src/auth/old-refresh.ts
        rename to src/auth/legacy-refresh.ts

        """
}
