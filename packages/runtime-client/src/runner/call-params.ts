import { asRecord } from "@aven/agents/values";
import { SEMVER_RE } from "@aven/protocol/release";
import { DIFF_SCOPES, MACHINE_OPS } from "@aven/protocol/runtime-wire";
import type {
  ArtifactsReadParams,
  ComputerCallParams,
  DiffGetParams,
  DiffScope,
  FilesCallParams,
  FoldersCommitsParams,
  FoldersCloneParams,
  FoldersCreateParams,
  FoldersFilesParams,
  FoldersListParams,
  FoldersReadmeParams,
  FilesSearchParams,
  GitActionParams,
  GitActionPayload,
  GitCommitDiffParams,
  GitCommitsParams,
  GitSnapshotParams,
  GitThreadWorkspacesParams,
  GitWorkspaceStatusParams,
  GitWorkspaceTarget,
  MachineCallParams,
  MessageMention,
  RunAttachment,
  ProcessWatchParams,
  ActionRunParams,
  ProcessesCallParams,
  RunnerUpdateParams,
  SandboxReleaseParams,
} from "@aven/protocol/types";
import type { SteerParams } from "../types";

const invalid = () => new Error("Invalid parameters");

const isDiffScope = (value: unknown): value is DiffScope =>
  (DIFF_SCOPES as readonly unknown[]).includes(value);

export function diffGetParams(params: unknown): DiffGetParams {
  const { threadId, scope, summaryOnly, branchOnly } = asRecord(params);

  if (typeof threadId !== "string" || !isDiffScope(scope)) throw invalid();

  if (summaryOnly !== undefined && typeof summaryOnly !== "boolean") throw invalid();

  if (branchOnly !== undefined && typeof branchOnly !== "boolean") throw invalid();

  return {
    threadId,
    scope,
    summaryOnly: summaryOnly === true ? true : undefined,
    branchOnly: branchOnly === true ? true : undefined,
  };
}

export function filesCallParams(params: unknown): FilesCallParams {
  const { threadId, path } = asRecord(params);

  if (typeof threadId !== "string" || typeof path !== "string") throw invalid();

  return { threadId, path };
}

export function filesSearchParams(params: unknown): FilesSearchParams {
  const { threadId, query } = asRecord(params);

  if (typeof threadId !== "string" || typeof query !== "string") throw invalid();

  return { threadId, query };
}

export function artifactsReadParams(params: unknown): ArtifactsReadParams {
  const { threadId, name } = asRecord(params);

  if (typeof threadId !== "string" || typeof name !== "string") throw invalid();

  return { threadId, name };
}

export function processesCallParams(params: unknown): ProcessesCallParams {
  const { threadId, processId } = asRecord(params);

  if (typeof threadId !== "string") throw invalid();

  if (processId !== undefined && typeof processId !== "string") throw invalid();

  return { threadId, processId };
}

export function actionRunParams(params: unknown): ActionRunParams {
  const { threadId, command } = asRecord(params);

  if (typeof threadId !== "string") throw invalid();

  if (typeof command !== "string" || command.trim() === "") throw invalid();

  return { threadId, command };
}

export function runnerUpdateParams(params: unknown): RunnerUpdateParams {
  const { release } = asRecord(params);

  if (release === undefined || release === null) return {};

  if (typeof release !== "string" || !SEMVER_RE.test(release)) throw invalid();

  return { release };
}

export function sandboxReleaseParams(params: unknown): SandboxReleaseParams {
  const { threadId } = asRecord(params);

  if (typeof threadId !== "string") throw invalid();

  return { threadId };
}

export function computerCallParams(params: unknown): ComputerCallParams & { bot: boolean } {
  const { threadId, bot } = asRecord(params);

  if (typeof threadId !== "string") throw invalid();

  return { threadId, bot: bot === true };
}

export function steerParams(params: unknown): SteerParams {
  const { runId, steerId, prompt, mentions, attachments } = asRecord(params);

  if (typeof runId !== "string" || typeof steerId !== "string" || typeof prompt !== "string")
    throw invalid();

  if (mentions !== undefined && !Array.isArray(mentions)) throw invalid();

  if (
    attachments !== undefined &&
    (!Array.isArray(attachments) ||
      !attachments.every((file) => {
        const { name, mediaType, size, data } = asRecord(file);
        return (
          typeof name === "string" &&
          typeof mediaType === "string" &&
          typeof size === "number" &&
          typeof data === "string"
        );
      }))
  ) {
    throw invalid();
  }

  return {
    runId,
    steerId,
    prompt,
    mentions: mentions as MessageMention[] | undefined,
    attachments: attachments as RunAttachment[] | undefined,
  };
}

export function foldersListParams(params: unknown): FoldersListParams {
  const { path } = asRecord(params);

  if (path === undefined || path === null) return {};

  if (typeof path !== "string" || path.length > 4096) throw invalid();

  return { path };
}

export function foldersCreateParams(params: unknown): FoldersCreateParams {
  const { path, name } = asRecord(params);

  if (typeof path !== "string" || typeof name !== "string") throw invalid();

  return { path, name };
}

export function foldersCloneParams(params: unknown): FoldersCloneParams {
  const { repository } = asRecord(params);

  if (typeof repository !== "string" || repository.length === 0 || repository.length > 500) {
    throw invalid();
  }

  return { repository };
}

export function foldersFilesParams(params: unknown): FoldersFilesParams {
  const { folder, path } = asRecord(params);

  if (typeof folder !== "string" || folder.length > 4096) throw invalid();

  if (path === undefined || path === null) return { folder };

  if (typeof path !== "string" || path.length > 4096) throw invalid();

  return { folder, path };
}

export function foldersReadmeParams(params: unknown): FoldersReadmeParams {
  const { folder } = asRecord(params);

  if (typeof folder !== "string" || folder.length > 4096) throw invalid();

  return { folder };
}

export function foldersCommitsParams(params: unknown): FoldersCommitsParams {
  const { folder, page } = asRecord(params);

  if (typeof folder !== "string" || folder.length > 4096) throw invalid();

  if (page === undefined || page === null) return { folder };

  if (typeof page !== "number" || !Number.isInteger(page) || page < 1 || page > 10_000) {
    throw invalid();
  }

  return { folder, page };
}

const WATCH_PHASES = ["arm", "settle", "suspend"] as const;

export function processWatchParams(params: unknown): ProcessWatchParams {
  const { threadId, phase } = asRecord(params);

  if (typeof threadId !== "string" || !(WATCH_PHASES as readonly unknown[]).includes(phase)) {
    throw invalid();
  }

  return { threadId, phase: phase as ProcessWatchParams["phase"] };
}

export function machineCallParams(params: unknown): MachineCallParams {
  const { threadId, op, args } = asRecord(params);

  if (typeof threadId !== "string" || !(MACHINE_OPS as readonly unknown[]).includes(op)) {
    throw invalid();
  }

  return { threadId, op: op as MachineCallParams["op"], args };
}

function parseWorkspaceTarget(raw: unknown): GitWorkspaceTarget {
  const rec = asRecord(raw);

  if (rec.kind === "project" && typeof rec.folder === "string" && rec.folder.length <= 4096) {
    return { kind: "project", folder: rec.folder };
  }

  if (rec.kind === "thread" && typeof rec.threadId === "string" && rec.threadId.length > 0) {
    return { kind: "thread", threadId: rec.threadId };
  }

  throw invalid();
}

export function gitSnapshotParams(params: unknown): GitSnapshotParams {
  const { folder, threadIds } = asRecord(params);

  if (typeof folder !== "string" || folder.length === 0 || folder.length > 4096) throw invalid();

  if (
    threadIds !== undefined &&
    (!Array.isArray(threadIds) || !threadIds.every((id) => typeof id === "string"))
  ) {
    throw invalid();
  }

  return { folder, threadIds };
}

export function gitCommitsParams(params: unknown): GitCommitsParams {
  const { folder, page, limit, branch, search, author, path } = asRecord(params);

  if (typeof folder !== "string" || folder.length === 0 || folder.length > 4096) throw invalid();

  if (page !== undefined && (typeof page !== "number" || !Number.isInteger(page) || page < 1)) {
    throw invalid();
  }

  if (limit !== undefined && (typeof limit !== "number" || !Number.isInteger(limit) || limit < 1)) {
    throw invalid();
  }

  if (branch !== undefined && typeof branch !== "string") throw invalid();

  if (search !== undefined && typeof search !== "string") throw invalid();

  if (author !== undefined && typeof author !== "string") throw invalid();

  if (path !== undefined && typeof path !== "string") throw invalid();

  return { folder, page, limit, branch, search, author, path };
}

export function gitThreadWorkspacesParams(params: unknown): GitThreadWorkspacesParams {
  const { threadIds } = asRecord(params);

  if (!Array.isArray(threadIds) || !threadIds.every((id) => typeof id === "string")) {
    throw invalid();
  }

  return { threadIds };
}

export function gitCommitDiffParams(params: unknown): GitCommitDiffParams {
  const { folder, sha } = asRecord(params);

  if (typeof folder !== "string" || folder.length === 0 || folder.length > 4096) throw invalid();

  if (typeof sha !== "string" || sha.length < 4 || sha.length > 64) throw invalid();

  return { folder, sha };
}

export function gitWorkspaceStatusParams(params: unknown): GitWorkspaceStatusParams {
  const { target, filePath, staged } = asRecord(params);
  const parsedTarget = parseWorkspaceTarget(target);

  if (filePath !== undefined && (typeof filePath !== "string" || filePath.length > 4096)) {
    throw invalid();
  }

  if (staged !== undefined && typeof staged !== "boolean") throw invalid();

  return { target: parsedTarget, filePath, staged };
}

const GIT_ACTION_OPS = new Set<GitActionPayload["op"]>([
  "fetch",
  "pull",
  "push",
  "checkout",
  "stage",
  "unstage",
  "discard",
  "commit",
  "conflict.abort",
  "conflict.continue",
  "worktree.prune",
  "worktree.remove",
  "branches.cleanup",
]);

export function gitActionParams(params: unknown): GitActionParams {
  const { target, action, auth } = asRecord(params);
  const parsedTarget = parseWorkspaceTarget(target);
  const actionRec = asRecord(action);

  if (
    typeof actionRec.op !== "string" ||
    !GIT_ACTION_OPS.has(actionRec.op as GitActionPayload["op"])
  ) {
    throw invalid();
  }

  let parsedAuth: GitActionParams["auth"];

  if (auth !== undefined && auth !== null) {
    const authRec = asRecord(auth);

    if (typeof authRec.token !== "string" || typeof authRec.login !== "string") throw invalid();

    parsedAuth = {
      token: authRec.token,
      login: authRec.login,
      name: typeof authRec.name === "string" ? authRec.name : null,
    };
  }

  return {
    target: parsedTarget,
    action: action as GitActionPayload,
    auth: parsedAuth,
  };
}
