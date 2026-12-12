import {
  actionRunParams,
  artifactsReadParams,
  computerCallParams,
  diffGetParams,
  filesCallParams,
  foldersCloneParams,
  foldersCreateParams,
  foldersCommitsParams,
  foldersFilesParams,
  foldersListParams,
  foldersReadmeParams,
  filesSearchParams,
  gitActionParams,
  gitCommitDiffParams,
  gitCommitsParams,
  gitSnapshotParams,
  gitThreadWorkspacesParams,
  gitWorkspaceStatusParams,
  machineCallParams,
  processWatchParams,
  processesCallParams,
  runnerUpdateParams,
  sandboxReleaseParams,
  steerParams,
} from "./call-params";
import { createFolder, listFolders, resolved, servedPath } from "../files/folder-browser";
import { createMachineCalls } from "./machine-calls";
import { listCommits, listFiles, readReadme } from "../files/folder-contents";
import {
  readGitCommitDiff,
  readGitCommits,
  readGitSnapshot,
  readGitWorkspaceStatus,
  readThreadWorkspaces,
} from "../git/git-center";
import { runGitAction } from "../git/git-center-actions";
import { readThreadDiff } from "../git/thread-diff";
import { listDirectory, readWorkspaceFile, searchWorkspace } from "../files/workspace-files";
import type {
  FilesCallMethod,
  GitWorkspaceTarget,
  ProcessesCallMethod,
  RunnerCallMethod,
  RunnerUpdateResult,
} from "@aven/protocol/types";
import type { RunnerCallsContext } from "../types";

const UPDATE_DELAY_MS = 1000;

export function createRunnerCalls({
  sandbox,
  boxes,
  idle,
  processEnds,
  machineProcesses,
  update,
  steer,
  dirs = [],
  clone,
  stopped,
}: RunnerCallsContext) {
  const machineCall = createMachineCalls({ sandbox, boxes, idle, machineProcesses, stopped });
  const inFlightDiffs = new Map<
    string,
    { token: symbol; promise: Promise<Awaited<ReturnType<typeof readThreadDiff>>> }
  >();

  async function diffOf(params: unknown) {
    const { threadId, scope, summaryOnly, branchOnly } = diffGetParams(params);
    const key = `${threadId}:${scope}:${summaryOnly ? "s" : ""}:${branchOnly ? "b" : ""}`;
    const existing = inFlightDiffs.get(key);

    if (existing) return existing.promise;

    const token = Symbol();
    const promise = (async () => {
      const root = await sandbox.workspace(threadId);
      return root ? readThreadDiff(root, scope, { summaryOnly, branchOnly }) : null;
    })().finally(() => {
      if (inFlightDiffs.get(key)?.token === token) inFlightDiffs.delete(key);
    });
    inFlightDiffs.set(key, { token, promise });
    return promise;
  }

  async function filesOf(method: Exclude<FilesCallMethod, "files.search">, params: unknown) {
    const { threadId, path } = filesCallParams(params);
    const root = await sandbox.workspace(threadId);

    if (!root) return null;

    return method === "files.list"
      ? { entries: await listDirectory(root, path) }
      : readWorkspaceFile(root, path);
  }

  async function searchOf(params: unknown) {
    const { threadId, query } = filesSearchParams(params);
    const root = await sandbox.workspace(threadId);
    return root ? await searchWorkspace(root, query) : null;
  }

  async function artifactOf(params: unknown) {
    const { threadId, name } = artifactsReadParams(params);
    return (await sandbox.artifacts?.read(threadId, name)) ?? null;
  }

  async function processesOf(method: ProcessesCallMethod, params: unknown) {
    const { threadId, processId } = processesCallParams(params);
    const box = boxes.get(threadId);

    if (method === "processes.list") return { processes: (await box?.processes.list()) ?? [] };

    if (!box || !processId) throw new Error("No such process");

    if (method === "processes.stop") {
      processEnds.ignore(threadId, processId);
      return { processes: await box.processes.stop(processId) };
    }

    return box.processes.logs(processId);
  }

  async function computerOf(params: unknown) {
    const { threadId } = computerCallParams(params);
    return (await sandbox.workspace(threadId)) ? { state: "awake" as const } : null;
  }

  async function wakeOf(params: unknown) {
    const { threadId, bot } = computerCallParams(params);
    await idle.starting(threadId);
    const box = await sandbox.acquire(
      { id: threadId, bot },
      bot
        ? undefined
        : async () => {
            throw new Error("The thread has no workspace yet");
          },
    );
    boxes.set(threadId, box);
    await box.start?.();
    idle.schedule(threadId);
    return { state: "awake" as const };
  }

  async function actionOf(params: unknown) {
    const { threadId, command } = actionRunParams(params);
    await wakeOf({ threadId });
    const box = boxes.get(threadId);

    if (!box) throw new Error("The computer is not running");

    const process = await box.processes.start(command);
    processEnds.ignore(threadId, process.id);
    return { process };
  }

  async function updateOf(params: unknown): Promise<RunnerUpdateResult> {
    const { release } = runnerUpdateParams(params);

    if (!update) return { status: "unsupported" };

    const reason = update.busy();

    if (reason) return { status: "busy", reason };

    setTimeout(() => update.start(release), UPDATE_DELAY_MS);
    return { status: "started" };
  }

  async function resolveGitTarget(target: GitWorkspaceTarget): Promise<string> {
    if (target.kind === "project") {
      return servedPath(await resolved(dirs), target.folder);
    }

    const root = await sandbox.workspace(target.threadId);

    if (!root) throw new Error("The thread has no workspace on this computer");

    return root;
  }

  function callOf(method: RunnerCallMethod, params: unknown) {
    if (method === "git.snapshot") {
      const { folder, ...rest } = gitSnapshotParams(params);
      return resolved(dirs)
        .then((allowed) => servedPath(allowed, folder))
        .then((root) => readGitSnapshot(root, rest, (threadId) => sandbox.workspace(threadId)));
    }

    if (method === "git.commits") {
      const { folder, ...rest } = gitCommitsParams(params);
      return resolved(dirs)
        .then((allowed) => servedPath(allowed, folder))
        .then((root) => readGitCommits(root, rest));
    }

    if (method === "git.threadWorkspaces") {
      const { threadIds } = gitThreadWorkspacesParams(params);
      return readThreadWorkspaces(threadIds, (threadId) => sandbox.workspace(threadId)).then(
        (workspaces) => ({ workspaces }),
      );
    }

    if (method === "git.commitDiff") {
      const { folder, sha } = gitCommitDiffParams(params);
      return resolved(dirs)
        .then((allowed) => servedPath(allowed, folder))
        .then((root) => readGitCommitDiff(root, sha));
    }

    if (method === "git.workspaceStatus") {
      const { target, filePath, staged } = gitWorkspaceStatusParams(params);
      return resolveGitTarget(target).then((root) =>
        readGitWorkspaceStatus(root, { filePath, staged }),
      );
    }

    if (method === "git.action") {
      const { target, action, auth } = gitActionParams(params);
      return resolveGitTarget(target).then((root) => runGitAction(root, action, auth));
    }

    if (method === "runner.update") return updateOf(params);

    if (method === "folders.list") return listFolders(dirs, foldersListParams(params).path);

    if (method === "folders.create") {
      const { path, name } = foldersCreateParams(params);
      return createFolder(dirs, path, name);
    }

    if (method === "folders.clone") {
      if (!clone) throw new Error("This runner cannot clone a repository");

      return clone(foldersCloneParams(params).repository);
    }

    if (method === "folders.files") {
      const { folder, path } = foldersFilesParams(params);
      return listFiles(dirs, folder, path);
    }

    if (method === "folders.readme") return readReadme(dirs, foldersReadmeParams(params).folder);

    if (method === "folders.commits") {
      const { folder, page } = foldersCommitsParams(params);
      return listCommits(dirs, folder, page);
    }

    if (method === "run.steer") return steer(steerParams(params));

    if (method === "actions.run") return actionOf(params);

    if (method === "computer.status") return computerOf(params);

    if (method === "computer.wake") return wakeOf(params);

    if (method === "diff.get") return diffOf(params);

    if (method === "artifacts.read") return artifactOf(params);

    if (method === "files.list" || method === "files.read") return filesOf(method, params);

    if (method === "files.search") return searchOf(params);

    if (method === "processes.list" || method === "processes.stop" || method === "processes.logs")
      return processesOf(method, params);

    if (method === "machine.call") return machineCall(machineCallParams(params));

    if (method === "process.watch") {
      const { threadId, phase } = processWatchParams(params);

      if (phase === "arm") return machineProcesses.begin(threadId);

      machineProcesses.end(threadId, phase);
      idle.schedule(threadId);
      return Promise.resolve(null);
    }

    if (method === "sandbox.release") {
      const { threadId } = sandboxReleaseParams(params);
      return idle.releaseNow(threadId).then(async (released) => {
        await sandbox.putAway?.(threadId);
        return { released };
      });
    }

    throw new Error(`Unknown call ${method}`);
  }

  return Object.assign(callOf, { close: () => machineCall.close() });
}
