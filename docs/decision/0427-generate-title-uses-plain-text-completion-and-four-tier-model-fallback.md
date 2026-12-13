# Generate title uses plain-text completion and a four-tier model fallback

Status: accepted. Supersedes in part 0408 (replaces tool-call extraction with plain-text completion, raises timeout to 30s, exchanges Vertex credentials, and expands the model fallback chain). Decided 2026-12-13.

## Context

`threads/title.ts` previously called `@anvia/core/extractor`'s `extract()`, which requires the model to call a `submit` tool (`toolChoice: "required"`). Models with `capabilities.forcedToolChoice === false` (such as Claude 5.5 models) downgrade `toolChoice` to `"auto"`, and often answer with plain text, causing `extract()` to throw `"The model did not call the submit tool"`. OpenAI-compatible endpoints can also reject forced tool calls or JSON Schema length bounds.

In addition, `title.ts` silently swallowed all errors into `""`, bypassed the user's configured Small Models preference and the thread's own native model, sent raw Vertex AI service-account JSON instead of an exchanged OAuth access token, and used a 15-second timeout that risked cutting off reasoning models.

## Decision

- Replace `extract()` with plain `generateCompletion()` (`@anvia/core/completion`) with no tools, no `outputSchema`, `retries: false`, and no `maxTokens` cap. `cleanTitle` takes the first non-empty line before stripping quotes, `Title:` prefixes, and trailing punctuation.
- Log title-generation failures via `console.error` before returning `422 UnprocessableError`.
- Exchange Vertex AI service-account JSON via `googleAccessToken` (`prepareTitleConfig`) before building the model.
- Raise `TITLE_TIMEOUT_MS` to 30 seconds and forward `request.signal` from `POST /threads/:id/title`.
- Resolve the titling model in four tiers: the person's configured Small model (`preferencesService.followUps`) → the server small model (`serverModelsService.small`) → the thread's own native provider/model → the person's default native provider (`resolveModel`). Invalid or deleted selections (`InvalidSelectionError`) fall through to the next tier.

## Consequences

- Plain-text completion works across Anthropic, OpenAI, Gemini, Vertex AI, Bedrock, Azure, and OpenAI-compatible providers without relying on forced tool calls.
- A person's explicit Small Models choice now governs both follow-up suggestions and thread titles, matching the Settings UI.
- Server logs capture the underlying provider error when generation fails.
