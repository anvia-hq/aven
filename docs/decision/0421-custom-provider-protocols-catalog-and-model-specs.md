# Custom provider protocols, catalog matching, and model specs

Status: accepted. Extends 0141 (OpenAI-compatible presets) and 0352 (reasoning levels and model facts).

## Context

`openai-compatible` providers previously resolved model metadata from only two sources: LiteLLM's `/model/info` or DeepSeek's `context_window` / `effort` fields on `GET /models`, followed by `models.dev` matched solely against the 10 hardcoded preset hosts in `COMPATIBLE_VENDORS`. Any other endpoint (vLLM, OpenRouter proxies, Fireworks, Together, Ollama, corporate gateways) fell through to `contextWindow: null` ("Model size unknown") and had no way to override model limits, use the OpenAI Responses API or Anthropic Messages API, or configure models when `/models` was unavailable.

## Decision

- **Four-tier per-field metadata resolution (`compatibleModelFacts`, `model-facts.ts`):**
  1. **Custom model spec** stored on `providers.custom_models` for that `modelId` (highest priority).
  2. **Multi-dialect live server probe (`gateway-info.ts`):** `/model/info`, then `/models` reading `context_window`, `context_length`, `max_model_len`, `top_provider.context_length`, `max_input_tokens`, and `architecture.input_modalities` / `modalities.input` for vision.
  3. **Catalog vendor match (`model-catalog.ts`):** explicit `providers.catalog_vendor`, else `COMPATIBLE_VENDORS` host match, else matching the base URL host against any provider's `api` URL in `models.dev` (stripping `:free` / `:latest` / `@...` tags when looking up).
  4. **Cross-provider `models.dev` model-name fallback (`modelCatalog.modelByName`):** resolves `vendor/model` prefixes and normalized model basenames (prioritizing canonical first-party vendors, then the common context-window index).
- **Decoupled wire protocols (`wire_protocol`):** `openai-compatible` providers support `openai-chat` (default), `openai-responses`, and `anthropic` (Anthropic Messages API) at the provider level and per custom model, without changing `WIRE_VERSION` (`RunModel` carries optional `api?: "chat" | "responses"` and uses `provider: "anthropic"` when routing Anthropic-compatible endpoints).
- **Stored `catalog_vendor` and `custom_models` on `providers`:** allows linking proxies to a `models.dev` vendor and manually defining or overriding models (`id`, `label`, `contextWindow`, `maxOutputTokens`, `supportsImages`, `effortLevels`, `defaultEffort`, `wireProtocol`).

## Consequences

- Threads on custom endpoints (OpenRouter, vLLM, Together, Fireworks, proxies, local models) receive accurate context windows for the Context card and automatic compaction.
- Users can add custom models even when an endpoint has no `/models` listing, and override any model's context size, vision capability, effort levels, or wire protocol in Settings > Providers.
