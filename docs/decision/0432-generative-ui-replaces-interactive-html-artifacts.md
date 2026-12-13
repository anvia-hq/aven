# Generative UI replaces interactive HTML artifacts

Status: accepted. Supersedes 0181 (interactive HTML pages in a sandboxed frame), and supersedes 0272 in part (bots no longer send HTML pages; other document and media artifacts remain). Decided 2026-12-13.

## Context

Decision 0181 let coding agents build self-contained HTML pages in `/workspace` and show them in a sandboxed iframe via `show_artifact` (and 0272 let bots attach HTML pages via `send_message`). That required a sandbox bundling step, depended on the runner staying online to serve the artifact bytes, could not talk back to Aven (`connect-src 'none'`), and needed an injected resize/theme bridge script.

`@anvia/core` 1.28.0, `@anvia/extensions` 0.9.0 (`@anvia/extensions/tools/ui`), `@anvia/react` 1.6.0 (`@anvia/react/ui`), and `@anvia/client` 1.12.0 introduce a typed Generative UI architecture (`defineUITool`, `defineComposeUITool`, `createToolUIRenderer`, `createComposedUIRenderer`, `requiresResponse` tool-response interactions, and progressive streaming via `tool_call_delta` + `parsePartialComposedUITree`).

## Decision

- **Retire interactive HTML artifacts cleanly.** Remove `htmlType` from `packages/agents/src/artifact-type.ts`, reject `text/html` in `show_artifact` and `keepFiles`, delete `apps/control-plane/src/modules/artifacts/html-frame.ts`, `apps/platform/src/modules/threads/components/artifact-frame.tsx`, `use-artifact-frame.ts`, and `e2e/artifact-page.spec.ts`. `GET /threads/:id/artifacts/:name` and `GET /bots/:id/artifacts/:name` answer `410 Gone` for any legacy `text/html` bytes, and `ArtifactGrid` / `ArtifactBody` show a quiet retired notice for historical rows. Images and videos stay on `show_artifact`.
- **Shared browser-safe catalog in `@aven/generative-ui`.** Keep `packages/protocol` free of runtime UI logic and declare all UI tools in `packages/generative-ui`:
  - Base presets from `@anvia/extensions/tools/ui` (`show_chart`, `show_table`) plus custom high-leverage standalone and composable components: `rich_chart` (Recharts area/bar/stacked_bar/line/pie/donut/scatter/radar/composed), `comparison_matrix`, `markdown_block`, `code_block`, `diff_view`, `timeline`, `meter_group` (bars and vertical sticks), `accordion`, `kv_list`, `callout`, `diagram` (lazy-loaded Mermaid with strict security level, pan/zoom, and source toggle), `computed_metric` (zero-`eval` formula evaluator bound to `$path` state), `interactive_calc` (sliders, numeric inputs, toggles, selects, presets, live formula outputs, and Apply prompt template), `variant_switcher` (tabbed or side-by-side design/code option previewer with live HTML/CSS previews and Apply actions), and `html_preview` (sandboxed `srcdoc` `iframe` with `sandbox="allow-scripts"`, strict zero-network CSP, Aven theme CSS variables, desktop/mobile viewport toggle, auto-height resize, and `window.aven.sendMessage` bridge for interactive web-UI prototypes).
  - Extended `compose_ui` via `defineComposeUITool({ components, maxDepth: 8, maxNodes: 100 })` and interactive `prompt_form` (`requiresResponse: true`, lean form-only catalog) for validated multi-field suspend/resume forms.
- **Wire across every backend and bots without bumping `WIRE_VERSION`.**
  - Add optional `ui?: ToolUiPayload` on `ToolPart` and `BotChatMessage` / `bot.say`, and optional `tool_ui_delta` on `RunEvent` (added to `ALLOWED_RUN_EVENT_TYPES`) for progressive `compose_ui` / `prompt_form` streaming from `tool_call_delta`.
  - Register generative UI tools on the native coding agent (`coding-agent.ts`, omitted on subagents when `questions: false`), on the Claude/Codex in-process Aven MCP server (`packages/agent-backend/src/mcp.ts`, with `prompt_form` parking via `tool-response` continuations), and on every bot (`bot-agent.ts`, `talk-replier.ts`, and `bot-replies.ts` — including bots with no computer).
  - Redact secrets recursively on `tool.ui` and `tool_ui_delta` and cap serialized payloads at 256 KiB.
  - Add `POST /threads/:id/respond-ui` (`runs.respondUi`) to resume `tool-response` continuations validated with `assertAgentInteractionResponse`, and allow `POST /threads/:id/decline` to decline pending interactive forms.
- **Render natively in `apps/platform` without `ChatProvider`.** Use `@anvia/react/ui`'s ChatProvider-independent `createToolUIRenderer` and `createComposedUIRenderer` with `ComposedLayoutOverrides` mapped to `@aven/ui` Base UI components and Aven semantic tokens (`--graph-1..6`, `--success`, `--info`, `--meter`, `--destructive`). Wire `send_message`, `client_action` (`open_file`, `open_changes`, `copy_text`, `open_port`, `export_data`), and `submit_form` via `GenerativeUiHostContext` in both threads and bot chats, with fullscreen expansion and read-only viewer guards.

## Consequences

- Generated UIs are persisted directly inside the conversation's `tool-call` messages in Postgres: they reload instantly even when the thread's runner or sandbox is offline, and require no sandbox build step.
- Bots without a computer can now render charts, tables, comparisons, diagrams, calculators, and composed cards directly in bot chat.
- Structured dashboards, charts, tables, calculators, forms, timelines, diffs, and diagrams render natively as React/Base UI components, while bespoke live web-UI prototypes render through `html_preview` / `variant_switcher` inside a zero-network `srcdoc` sandbox (`sandbox="allow-scripts"`) persisted inside the message itself.
- Swift clients ignore the optional `ui` field on decode and show the tool's projected target label.
