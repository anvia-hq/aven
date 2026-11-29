import { afterEach, describe, expect, test } from "bun:test";
import { lstat, mkdir, mkdtemp, readFile, rm, symlink, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

import {
  readGitCommitDiff,
  readGitCommits,
  readGitSnapshot,
  readGitWorkspaceStatus,
  readThreadWorkspaces,
  runCenterGit,
} from "./git-center";
import { runGitAction } from "./git-center-actions";

const cleanupDirs: string[] = [];

afterEach(async () => {
  while (cleanupDirs.length > 0) {
    const dir = cleanupDirs.pop();

    if (dir) await rm(dir, { recursive: true, force: true });
  }
});

async function createTempRepo() {
  const dir = await mkdtemp(join(tmpdir(), "aven-git-center-"));
  cleanupDirs.push(dir);
  await runCenterGit(dir, ["init", "-b", "main"]);
  await runCenterGit(dir, ["config", "user.name", "Test User"]);
  await runCenterGit(dir, ["config", "user.email", "test@example.com"]);
  await writeFile(join(dir, "README.md"), "# Hello\n");
  await runCenterGit(dir, ["add", "README.md"]);
  await runCenterGit(dir, ["commit", "-m", "Initial commit"]);
  return dir;
}

describe("git-center runner engine", () => {
  test("reads split snapshot, paginated commits, WIP summary, and commit diffs", async () => {
    const repo = await createTempRepo();
    await runGitAction(repo, { op: "checkout", ref: "main", createBranch: "feat/demo" });
    await writeFile(join(repo, "app.ts"), "export const x = 1;\n");
    await runGitAction(repo, { op: "stage", paths: ["app.ts"] });
    await runGitAction(repo, { op: "commit", message: "Add app.ts" });

    await writeFile(join(repo, "app.ts"), "export const x = 2;\n");
    await writeFile(join(repo, "notes.txt"), "draft\n");

    const snapshot = await readGitSnapshot(repo, {});
    expect(snapshot.isRepo).toBe(true);
    expect(snapshot.headBranch).toBe("feat/demo");
    expect(snapshot.defaultBranch).toBe("main");
    expect(snapshot.branches.map((b) => b.name).sort()).toEqual(["feat/demo", "main"]);
    expect(snapshot.wip.unstaged).toBe(1);
    expect(snapshot.wip.untracked).toBe(1);

    const history = await readGitCommits(repo, {});
    expect(history.isRepo).toBe(true);
    expect(history.commits.length).toBe(2);
    expect(history.commits[0]!.refs).toContain("feat/demo");

    const latestSha = history.commits[0]!.sha;
    const diff = await readGitCommitDiff(repo, latestSha);
    expect(diff.message).toBe("Add app.ts");
    expect(diff.filesChanged).toBe(1);
    expect(diff.patch).toContain("export const x = 1;");

    const status = await readGitWorkspaceStatus(repo, { filePath: "notes.txt" });
    expect(status.files.some((f) => f.path === "notes.txt" && f.status === "untracked")).toBe(true);
    expect(status.patch).toContain("+draft");

    const scanned = await readThreadWorkspaces(["t1"], async () => repo);
    expect(scanned.length).toBe(1);
    expect(scanned[0]!.threadId).toBe("t1");
    expect(scanned[0]!.branch).toBe("feat/demo");
    expect(scanned[0]!.wip.unstaged).toBe(1);
  });

  test("handles stage, unstage, and discard cleanly", async () => {
    const repo = await createTempRepo();
    await writeFile(join(repo, "README.md"), "# Updated\n");
    await writeFile(join(repo, "temp.txt"), "throwaway\n");

    await runGitAction(repo, { op: "stage", paths: ["README.md"] });
    const staged = await readGitWorkspaceStatus(repo);
    expect(staged.wip.staged).toBe(1);

    await runGitAction(repo, { op: "unstage", paths: ["README.md"] });
    const unstaged = await readGitWorkspaceStatus(repo);
    expect(unstaged.wip.staged).toBe(0);
    expect(unstaged.wip.unstaged).toBe(1);

    await runGitAction(repo, { op: "discard", paths: ["temp.txt"] });
    const afterDiscard = await readGitWorkspaceStatus(repo);
    expect(afterDiscard.files.some((f) => f.path === "temp.txt")).toBe(false);
  });

  test("detects merge conflicts and supports aborting cleanly", async () => {
    const repo = await createTempRepo();
    await runGitAction(repo, { op: "checkout", ref: "main", createBranch: "side" });
    await writeFile(join(repo, "README.md"), "# Side branch\n");
    await runGitAction(repo, { op: "stage", all: true });
    await runGitAction(repo, { op: "commit", message: "Side edit" });

    await runGitAction(repo, { op: "checkout", ref: "main" });
    await writeFile(join(repo, "README.md"), "# Main branch\n");
    await runGitAction(repo, { op: "stage", all: true });
    await runGitAction(repo, { op: "commit", message: "Main edit" });

    await runCenterGit(repo, ["merge", "side"]);

    const conflicted = await readGitSnapshot(repo, {});
    expect(conflicted.conflicts?.operation).toBe("merge");
    expect(conflicted.conflicts?.files).toContain("README.md");

    const aborted = await runGitAction(repo, { op: "conflict.abort" });
    expect(aborted.ok).toBe(true);

    const clean = await readGitSnapshot(repo, {});
    expect(clean.conflicts).toBeNull();
  });

  test("cleans up merged branches in batch while protecting main and rejecting unsafe inputs", async () => {
    const repo = await createTempRepo();
    await runCenterGit(repo, ["branch", "merged-feat"]);
    await runCenterGit(repo, ["branch", "merged-feat-2"]);

    const snapBefore = await readGitSnapshot(repo, {});
    const mergedBranch = snapBefore.branches.find((b) => b.name === "merged-feat");
    expect(mergedBranch?.merged).toBe(true);

    const cleaned = await runGitAction(repo, {
      op: "branches.cleanup",
      branches: ["merged-feat", "merged-feat-2", "main"],
    });
    expect(cleaned.summary).toContain("Deleted 2");
    const snapAfter = await readGitSnapshot(repo, {});
    expect(snapAfter.branches.map((b) => b.name)).toEqual(["main"]);

    await expect(runGitAction(repo, { op: "checkout", ref: "--option-injection" })).rejects.toThrow(
      /Invalid ref/,
    );
    await expect(runGitAction(repo, { op: "discard", paths: ["../outside.txt"] })).rejects.toThrow(
      /outside repository/,
    );
  });

  test("blocks discarding .git metadata or paths escaping via symlinks", async () => {
    const repo = await createTempRepo();
    const outsideDir = await mkdtemp(join(tmpdir(), "aven-git-center-outside-"));
    cleanupDirs.push(outsideDir);
    const outsideFile = join(outsideDir, "keep.txt");
    await writeFile(outsideFile, "important\n");

    await symlink(outsideDir, join(repo, "escaped-dir"));
    await symlink(outsideFile, join(repo, "file-link"));
    await mkdir(join(repo, "nested"), { recursive: true });
    await writeFile(join(repo, "nested", "scratch.txt"), "remove me\n");

    await expect(runGitAction(repo, { op: "discard", paths: [".git"] })).rejects.toThrow(
      /\.git metadata/,
    );
    await expect(runGitAction(repo, { op: "discard", paths: [".git/HEAD"] })).rejects.toThrow(
      /\.git metadata/,
    );
    await expect(runGitAction(repo, { op: "discard", paths: [".GIT/config"] })).rejects.toThrow(
      /\.git metadata/,
    );
    await expect(
      runGitAction(repo, { op: "discard", paths: ["escaped-dir/keep.txt"] }),
    ).rejects.toThrow(/escapes repository via symlink/);

    expect((await lstat(join(repo, ".git", "HEAD"))).isFile()).toBe(true);
    expect(await readFile(outsideFile, "utf8")).toBe("important\n");

    await runGitAction(repo, { op: "discard", paths: ["file-link", "nested/scratch.txt"] });
    expect(await lstat(join(repo, "file-link")).catch(() => null)).toBeNull();
    expect(await lstat(join(repo, "nested", "scratch.txt")).catch(() => null)).toBeNull();
    expect(await readFile(outsideFile, "utf8")).toBe("important\n");
  });

  test("decorates commits accurately with local refs, remote refs, and tags", async () => {
    const repo = await createTempRepo();
    await runCenterGit(repo, ["tag", "-a", "v1.0.0", "-m", "Release 1.0.0"]);

    const history = await readGitCommits(repo, {});
    expect(history.commits[0]!.tags).toContain("v1.0.0");
    expect(history.commits[0]!.refs).toContain("main");

    const diff = await readGitCommitDiff(repo, history.commits[0]!.sha);
    expect(diff.message).toBe("Initial commit");
  });

  test("handles regex metacharacters in commit search and untracked files in new directories", async () => {
    const repo = await createTempRepo();
    await mkdir(join(repo, "nested-dir"), { recursive: true });
    await writeFile(join(repo, "nested-dir", "new-file.ts"), "export const ok = true;\n");

    const status = await readGitWorkspaceStatus(repo, { filePath: "nested-dir/new-file.ts" });
    expect(status.files.some((f) => f.path === "nested-dir/new-file.ts")).toBe(true);
    expect(status.patch).toContain("export const ok = true;");

    await runGitAction(repo, { op: "stage", all: true });
    await runGitAction(repo, { op: "commit", message: "[wip] handle brackets (v1)" });

    const searched = await readGitCommits(repo, { search: "[wip]" });
    expect(searched.commits.length).toBe(1);
    expect(searched.commits[0]!.message).toBe("[wip] handle brackets (v1)");
  });
});
