import { dirname } from "node:path";

import { closeLens } from "@aven/agents/lens";
import { errorMessage } from "@aven/agents/values";
import { WIRE_VERSION, CloseCode } from "@aven/protocol/runtime-wire";
import { decodeViewerFrame } from "@aven/protocol/viewer-frame";

import { BotReplies, defaultCreateBotAgent } from "./bot-replies";
import { createControlPlaneCalls } from "./runner/control-plane-calls";
import { defaultCreateAgent } from "./runner/default-agents";
import { cpuSampler, readHostStats } from "./runner/host-stats";
import { IdleRelease } from "./sandboxes/idle-release";
import { createMachineProcessWatch } from "./processes/machine-process-watch";
import { PortTunnels } from "./port-tunnels";
import { ProcessEndWatch, ProcessWatchRecords } from "./processes/process-end-watch";
import { machineCallWait } from "./runner/machine-call-wait";
import { createSleepInhibitor } from "./runner/sleep-inhibitor";
import { PlacedWorkspaces } from "./sandboxes/placed-workspaces";
import { resolveWebSocketProxy } from "./proxy";
import { RemoteWorkspaces } from "./sandboxes/remote-workspaces";
import { createRunnerCalls } from "./runner/runner-calls";
import { TerminalSessions } from "./processes/terminal-sessions";
import { openAgentBackends } from "./runs/agent-backends";
import { readMachineGithubLogin } from "./security/github-login";
import { createRunDriver } from "./runs/run-driver";
import { RunOutbox, openRunDatabase } from "./runs/run-outbox";
import { RunRecords, agentsOf } from "./runs/run-records";
import type { ControlPlaneToRuntime, RuntimeToControlPlane } from "@aven/protocol/types";
import type { DriverContext, RuntimeOptions, ThreadSandbox, ViewerLink } from "./types";

export { defaultCreateAgent };

type BunWebSocket = WebSocket & {
  ping?: () => void;
  terminate?: () => void;
};

type WebSocketWithInit = new (
  url: string,
  init: string | string[] | { headers: Record<string, string>; proxy?: string },
) => BunWebSocket;

const DEFAULT_STATS_INTERVAL_MS = 15_000;
const DEFAULT_HEARTBEAT_INTERVAL_MS = 20_000;
const DEFAULT_HEARTBEAT_TIMEOUT_MS = 45_000;
const LOGIN_FRESH_MS = 60_000;

const RECONNECT_MIN_MS = 1_000;
const RECONNECT_MAX_MS = 30_000;
const DEFAULT_CALL_TIMEOUT_MS = 60_000;
const DEFAULT_IDLE_RELEASE_MS = 30 * 60_000;

export function controlPlaneBase(connectUrl: string) {
  const url = new URL(connectUrl.replace(/^ws/, "http"));
  const prefix = /^(.*)\/runtimes\/connect\/?$/.exec(url.pathname)?.[1] ?? "";
  return `${url.origin}${prefix}`;
}

export function startRuntime(options: RuntimeOptions) {
  const origin = controlPlaneBase(options.url);
  const createAgent = options.createAgent ?? defaultCreateAgent(origin);
  const callTimeoutMs = options.callTimeoutMs ?? DEFAULT_CALL_TIMEOUT_MS;
  const idleReleaseMs = options.idleReleaseMs ?? DEFAULT_IDLE_RELEASE_MS;
  const heartbeatIntervalMs = options.heartbeatIntervalMs ?? DEFAULT_HEARTBEAT_INTERVAL_MS;
  const heartbeatTimeoutMs =
    options.heartbeatTimeoutMs ??
    (options.heartbeatIntervalMs
      ? Math.max(options.heartbeatIntervalMs * 2, options.heartbeatIntervalMs + 50)
      : DEFAULT_HEARTBEAT_TIMEOUT_MS);
  const state = openRunDatabase(`${options.journalPath}.state`);
  const records = new RunRecords(state);
  const outbox = new RunOutbox(state);
  const backends = openAgentBackends(
    options.journalPath,
    new Set(records.all().flatMap((record) => (record.done ? [] : agentsOf(record)))),
    state,
  );
  const githubLogin = options.githubLogin ?? (options.host ? readMachineGithubLogin : undefined);
  const boxes = new Map<string, ThreadSandbox>();
  let socket: WebSocket | undefined;
  let stopped = false;
  let everOpened = false;
  let backoff = RECONNECT_MIN_MS;
  let retry: Timer | undefined;
  const connected = Promise.withResolvers<void>();
  connected.promise.catch(() => undefined);

  const rejectPendingReady = (reason: string) => {
    if (!everOpened) connected.reject(new Error(reason));
  };

  const send = (message: RuntimeToControlPlane) => {
    if (socket?.readyState !== WebSocket.OPEN) return false;

    socket.send(JSON.stringify(message));
    return true;
  };

  const sendBinary = (frame: Uint8Array<ArrayBuffer>) => {
    if (socket?.readyState === WebSocket.OPEN) socket.send(frame);
  };

  const viewerLink: ViewerLink = {
    send: (message) => void send(message),
    sendBinary,
    buffered: () => socket?.bufferedAmount ?? 0,
  };

  const terminals = new TerminalSessions(options.sandbox, viewerLink);
  const ports = new PortTunnels(viewerLink);

  const sendOrWarn = (message: RuntimeToControlPlane) => {
    if (!send(message)) console.warn(`Dropped a ${message.type} message: not connected`);
  };

  const calls = createControlPlaneCalls({ send, timeoutMs: callTimeoutMs });
  const { call, resend, settle } = calls;

  const report: DriverContext["report"] = (runId, make, source) => {
    const message = outbox.push(runId, make, source);

    if (message && outbox.attached(runId)) send(message);
  };

  const guestRuns = new Set<string>();
  const sleepInhibitor = createSleepInhibitor({ enabled: options.host === true });

  const syncSleep = () => {
    sleepInhibitor.setBusy(
      !stopped && (driver.live.size > 0 || guestRuns.size > 0 || bots.count > 0),
    );
  };

  const idle: IdleRelease = new IdleRelease({
    sandbox: options.sandbox,
    boxes,
    idleMs: idleReleaseMs,
    stopped: () => stopped,
    hasRun: (threadId) =>
      guestRuns.has(threadId) ||
      bots.has(threadId) ||
      [...driver.live.values()].some((run) => run.threadId === threadId),
    isWatched: (threadId) => terminals.count(threadId) > 0,
  });

  const processEnds = new ProcessEndWatch(
    {
      box: (threadId) => boxes.get(threadId),
      send,
      hasRun: (threadId) =>
        guestRuns.has(threadId) ||
        [...driver.live.values()].some((run) => run.threadId === threadId),
      stopped: () => stopped,
      pollMs: options.processPollMs,
    },
    new ProcessWatchRecords(state),
  );
  const rawMachineProcesses = createMachineProcessWatch(processEnds, guestRuns);
  const machineProcesses = {
    has: rawMachineProcesses.has,
    async begin(threadId: string) {
      await rawMachineProcesses.begin(threadId);
      syncSleep();
    },
    end(threadId: string, phase: "settle" | "suspend") {
      rawMachineProcesses.end(threadId, phase);
      syncSleep();
    },
  };

  const botMachines = new RemoteWorkspaces((botId) => (op, args) => {
    const replyId = bots.replyOnMachine(botId);

    if (!replyId) return Promise.reject(new Error("The computer is reached only during a reply"));

    return call("machine.call", { replyId, op, args }, machineCallWait(args));
  });

  const bots: BotReplies = new BotReplies({
    sandbox: options.sandbox,
    backends,
    machines: botMachines,
    machineCall: (botId) => botMachines.call(botId),
    createAgent: options.createBotAgent ?? defaultCreateBotAgent(origin),
    send,
    call,
    boxes,
    starting: (threadId) => {
      syncSleep();
      return idle.starting(threadId);
    },
    finished: (threadId) => {
      syncSleep();
      idle.schedule(threadId);
    },
    pause: options.typingPause,
  });

  const runOnMachine = (threadId: string) =>
    [...driver.live].find(([, run]) => run.threadId === threadId && run.machine)?.[0];
  const machines = new RemoteWorkspaces((threadId) => (op, args) => {
    const runId = runOnMachine(threadId);

    if (!runId) return Promise.reject(new Error("The computer is reached only during a run"));

    return call("machine.call", { runId, op, args }, machineCallWait(args));
  });
  const placed = new PlacedWorkspaces(options.sandbox, machines, (threadId) =>
    Boolean(runOnMachine(threadId)),
  );

  const driver = createRunDriver({
    backend: (kind) => backends.get(kind),
    machineCall: (threadId) => machines.call(threadId),
    records,
    outbox,
    sandbox: placed,
    createAgent,
    call,
    report,
    boxes,
    controlPlane: origin,
    starting: (threadId) => {
      syncSleep();

      if (!runOnMachine(threadId)) processEnds.arm(threadId);

      return idle.starting(threadId);
    },
    finished: (threadId, ended) => {
      syncSleep();
      idle.schedule(threadId);

      if (ended === "response") processEnds.settle(threadId);
      else processEnds.suspend(threadId);
    },
    stopped: () => stopped,
  });

  async function answer(id: string, work: () => Promise<unknown>) {
    try {
      sendOrWarn({ type: "reply", id, ok: true, result: await work() });
    } catch (error) {
      sendOrWarn({ type: "reply", id, ok: false, error: errorMessage(error) });
    }
  }

  const callOf = createRunnerCalls({
    sandbox: options.sandbox,
    boxes,
    idle,
    processEnds,
    machineProcesses,
    update: options.update && {
      start: options.update,
      busy: () =>
        driver.live.size > 0 || bots.count > 0
          ? "A run is going on this runner. Try again when it has finished."
          : undefined,
    },
    steer: (params) => driver.steer(params),
    dirs: options.dirs,
    clone: options.clone,
    stopped: () => stopped,
  });

  async function handle(message: ControlPlaneToRuntime) {
    switch (message.type) {
      case "run.start":
      case "run.resume":
        void driver.start(message);
        return;
      case "run.cancel":
        await driver.cancel(message.runId, message.reason);
        return;
      case "run.drain":
        await driver.drain(message.runId, message.reason);
        return;
      case "bot.reply":
        bots.start(message);
        return;
      case "bot.cancel":
        bots.cancel(message.replyId, message.reason);
        return;
      case "bot.attach":
        for (const missed of bots.attach(message.replyId, message.after)) send(missed);
        return;
      case "bot.ack":
        bots.ack(message.replyId);
        return;
      case "run.attach":
        for (const missed of outbox.attach(message.runId, message.after)) send(missed);
        void driver.restore(message.runId, message.secrets);
        return;
      case "run.ack":
        outbox.ack(message.runId);
        driver.forget(message.runId);
        return;
      case "terminal.open":
        terminals.open(message.viewerId, message.threadId, message);
        return;
      case "terminal.resize":
        terminals.resize(message.viewerId, message.cols, message.rows);
        return;
      case "terminal.close":
        terminals.close(message.viewerId);
        return;
      case "port.open":
        void ports.open(message.viewerId, message.port);
        return;
      case "port.close":
        ports.close(message.viewerId);
        return;
      case "call":
        await answer(message.id, () => callOf(message.method, message.params));
        return;
      case "reply":
        settle(message);
        return;
      default:
        message satisfies never;
    }
  }

  const cpu = cpuSampler();
  const statsEveryMs = options.statsIntervalMs ?? DEFAULT_STATS_INTERVAL_MS;
  let statsTimer: ReturnType<typeof setInterval> | undefined;
  let heartbeatTimer: ReturnType<typeof setInterval> | undefined;
  async function reportStats() {
    syncSleep();
    try {
      const stats = await readHostStats({
        home: dirname(options.journalPath),
        cpu,
        sandboxes: options.sandbox.running?.() ?? 0,
      });

      if (socket?.readyState === WebSocket.OPEN) send({ type: "host.stats", stats });
    } catch {}
  }

  let loginSeen: { login: string | null; at: number } | undefined;

  async function machineLogin() {
    if (!githubLogin) return undefined;

    if (loginSeen && Date.now() - loginSeen.at < LOGIN_FRESH_MS) return loginSeen.login;

    const login = await githubLogin().catch(() => null);
    loginSeen = { login, at: Date.now() };
    return login;
  }

  async function connect() {
    if (stopped) return;

    const login = await machineLogin();

    if (stopped) return;

    const proxy = resolveWebSocketProxy(options.url);
    const init = proxy
      ? { headers: { authorization: `Bearer ${options.token}` }, proxy }
      : { headers: { authorization: `Bearer ${options.token}` } };
    const ws = new (WebSocket as WebSocketWithInit)(options.url, init);
    ws.binaryType = "arraybuffer";
    socket = ws;
    let lastInboundAt = Date.now();
    const markAlive = () => {
      lastInboundAt = Date.now();
    };
    ws.addEventListener("pong", markAlive);
    ws.addEventListener("ping", markAlive);
    ws.onopen = () => {
      lastInboundAt = Date.now();
      backoff = RECONNECT_MIN_MS;
      outbox.detachAll();
      bots.detachAll();
      send({
        type: "hello",
        version: WIRE_VERSION,
        runs: outbox.ids(),
        botReplies: bots.ids(),
        build: options.build,
        canUpdate: options.update ? true : undefined,
        host: options.host ? true : undefined,
        dirs: options.dirs?.length ? options.dirs : undefined,
        backends: [...backends.offered],
        guests: guestRuns.size ? [...guestRuns] : undefined,
        github: login === undefined ? undefined : { login },
      });
      resend();
      everOpened = true;
      connected.resolve();
      clearInterval(statsTimer);
      void reportStats();
      statsTimer = setInterval(() => void reportStats(), statsEveryMs);
      clearInterval(heartbeatTimer);

      if (heartbeatIntervalMs > 0) {
        heartbeatTimer = setInterval(() => {
          if (socket !== ws || ws.readyState !== WebSocket.OPEN) return;

          if (Date.now() - lastInboundAt >= heartbeatTimeoutMs) {
            clearInterval(heartbeatTimer);
            console.warn(
              `Control plane connection stalled for ${heartbeatTimeoutMs}ms; reconnecting`,
            );

            if (typeof ws.terminate === "function") ws.terminate();
            else ws.close(4008, "Heartbeat timed out");

            return;
          }

          if (typeof ws.ping === "function") {
            try {
              ws.ping();
            } catch {}
          }
        }, heartbeatIntervalMs);
        heartbeatTimer.unref?.();
      }
    };
    ws.onmessage = (event) => {
      lastInboundAt = Date.now();

      if (event.data instanceof ArrayBuffer) {
        const frame = decodeViewerFrame(new Uint8Array(event.data));

        if (!frame) return;

        if (terminals.has(frame.viewerId)) terminals.write(frame.viewerId, frame.payload);
        else if (ports.has(frame.viewerId)) ports.write(frame.viewerId, frame.payload);

        return;
      }

      let message: ControlPlaneToRuntime;
      try {
        message = JSON.parse(String(event.data)) as ControlPlaneToRuntime;
      } catch {
        console.warn("Ignored a frame that is not valid JSON");
        return;
      }
      handle(message).catch((error: unknown) => {
        console.error(`Could not handle a ${message.type} message:`, error);
      });
    };
    ws.onclose = (event) => {
      clearInterval(statsTimer);
      clearInterval(heartbeatTimer);
      terminals.closeAll();
      ports.closeAll();
      bots.detachAll();

      if (event.code === CloseCode.UnsupportedVersion || event.code === CloseCode.Revoked) {
        const reason = event.reason || "Refused by the control plane";
        stopped = true;
        bots.abortAll(reason);
        rejectPendingReady(reason);
        options.onRefused?.(reason);
      } else {
        bots.abortNonResumable("The connection to the control plane dropped");
      }

      if (stopped) return;

      retry = setTimeout(() => void connect(), backoff);
      backoff = Math.min(backoff * 2, RECONNECT_MAX_MS);
    };
    ws.onerror = () => {};
  }

  void connect();

  return {
    ready: connected.promise,
    async stop() {
      stopped = true;
      rejectPendingReady("The runner is stopping");
      clearTimeout(retry);
      clearInterval(statsTimer);
      clearInterval(heartbeatTimer);
      sleepInhibitor.close();
      idle.cancelAll();
      processEnds.cancelAll();
      terminals.closeAll();
      ports.closeAll();
      calls.close("The runner is stopping");
      socket?.close();
      bots.abortAll("The runner is stopping");
      await backends.close();
      await Promise.all([driver.close(), bots.close("The runner is stopping")]);
      await idle.settled();
      await machines.dispose();
      await botMachines.dispose();
      await options.sandbox.dispose();
      await callOf.close();
      await closeLens();
      state.close();
    },
  };
}
