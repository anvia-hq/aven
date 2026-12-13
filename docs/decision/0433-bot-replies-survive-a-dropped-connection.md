# Bot replies survive a dropped connection

Status: accepted. Supersedes the part of [0059](0059-a-bot-has-a-computer-on-a-runner.md) that says a bot reply ends immediately when the runner's connection drops; builds on [0023](0023-runs-survive-a-dropped-connection.md).

## Context

Thread runs survive transient WebSocket drops because `RuntimeConnection.close` hands them to `RuntimeHub.hold` for the grace window (`DEFAULT_GRACE_MS = 120_000`) while the runner buffers events and reattaches on `hello` (0023). Bot replies were exempted in 0059: `RuntimeConnection.close` failed every active bot reply immediately with `"The runtime disconnected"`, `runner.ts` called `bots.abortAll` on `ws.onclose`, and `BotReplies` aborted on any `bot.say` attempted while disconnected. Long-running bot tasks on local or cloud runtimes therefore still failed on any brief WebSocket drop, and `cloudReconciler` did not count active bot replies when evaluating cloud sandbox idleness.

## Decision

- **Resumable bot replies without bumping `WIRE_VERSION`:** `bot.reply` carries optional `resumable: true`. Runners that support bot reply survival buffer `bot.say` and `bot.end` frames per `replyId` in an in-memory outbox (`BotReplyOutbox`) with monotonic `seq` starting at 1, keep resumable replies running across `ws.onclose`, list their held `replyId`s in `hello.botReplies`, replay missed frames on `bot.attach { replyId, after }`, and clear the outbox entry on `bot.ack { replyId }` (or `bot.cancel`).
- **Control plane hold and reclaim:** `RuntimeConnection.close` hands open bot replies to `RuntimeHub.hold` alongside open runs under the same grace period (`DEFAULT_GRACE_MS`), ending them immediately only when the runtime is explicitly cut off or shutting down. On reconnect, `RuntimeHub.reclaim` adopts held replies reported in `hello.botReplies` via `bot.attach`, cancels unknown replies, and fails missing held replies (`"The runtime restarted"`, or `"The runtime disconnected"` for older runners omitting `botReplies`). `RuntimeHub.cancelBotReply` records cancellations for held replies and delivers them upon reattach.
- **Backward compatibility:** Older control planes omit `resumable`, so newer runners still abort non-resumable replies on `ws.onclose`. Older runners omit `hello.botReplies`, so newer control planes fail their held replies on reconnect without sending `bot.attach` or `bot.ack`.
- **Idempotent memory appends:** `answerBotMemory` deduplicates `bot.memory` `append` calls by `(runId, turn)` so a call re-sent by `createControlPlaneCalls.resend` after a reconnect never inserts duplicate messages.
- **Cloud sandbox awareness:** `RuntimeHub.hasBotActivity(runtimeId)` reports live and held bot replies (including control-plane-hosted replies targeting `machine === runtimeId`), `cloudReconciler` treats active bot replies as running work, and `RemoteBotReplier` refreshes `runtimeActivity` across bot reply lifecycle events.

## Consequences

- Long-running bot replies now survive brief WebSocket drops and network blips just like thread runs, and cloud sandboxes running a bot are no longer reaped as idle mid-reply.
- Bot replies are still not restarted across a full runner or control-plane process restart; their outbox is in-memory only and fails cleanly if the runner restarts or stays disconnected past the grace window.
