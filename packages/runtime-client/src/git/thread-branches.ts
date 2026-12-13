const THREAD_BRANCH = /^([A-Za-z0-9._/-]+\/[0-9a-f]{8})(?:-[^/]*)?$/;

export const threadBranchFamily = (branch: string) => THREAD_BRANCH.exec(branch)?.[1] ?? null;
