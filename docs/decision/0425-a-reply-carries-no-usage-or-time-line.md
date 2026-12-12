# A reply carries no usage or time line

Status: accepted. Decided 2026-12-12.

## Context

Under every finished reply a faint line showed the context used, the tokens in and out, and the time the reply finished. The overview column already shows the context and the usage of the thread, so the line repeated it under every reply and made a long thread busier.

## Decision

- A finished reply ends with its proof strip and nothing after it. `response-meta.tsx` is removed, and with it `formatDateTime` and `formatFullDateTime`, which nothing else used.
- The thread's context and usage stay in the overview column's Context and Usage cards.

## Consequences

- When a reply finished is no longer shown in the thread.
