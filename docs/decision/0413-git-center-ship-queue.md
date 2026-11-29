# Git Center is a hybrid Ship Queue built for software-factory throughput

Status: accepted. Supersedes 0397. Decided 2026-11-29.

## Context

Decision 0397 introduced Git Center as a GitKraken-style 3-pane desktop git client (multi-project top tabs, 9-button toolbar, permanent refs sidebar, commit graph, and working-tree staging) backed by a monolithic `/snapshot` endpoint. In practice:

- **Performance and rate-limit storms:** Read-only GitHub snapshots executed ~66 REST requests per load (mainly per-branch `/commits` and `/compare` calls for 30 branches); live snapshots spawned up to ~138 concurrent `git` subprocesses across the main checkout and 25 thread workspaces (`git status -uall`); un-debounced filter inputs multiplied those calls per keystroke.
- **Software-factory UX mismatch:** Because coding agents create ephemeral `aven/*` branches and handle branching, stashing, cherry-picking, and reflog recovery, exposing 20+ manual Git buttons and a 30-row stale-branch list got in the way of the real human bottleneck: triaging open PRs across repositories, dispatching agents to fix CI/reviews/conflicts, and merging green PRs quickly.

## Decision

- **2-pane hybrid Ship Queue (`Pull Requests` / `Unshipped` / `History`) with `All Repositories` at `/git`.** The left shell sidebar is the single repository switcher (`All Repositories` + per-project links); the duplicate top tab bar, 9-button toolbar, and permanent refs sidebar are removed.
- **Single-call GraphQL PR queue.** `github.listPulls(..., "open")` uses one GraphQL query per repository to return open PRs with CI status rollup, mergeability, review decision, diff stats, and unresolved review-thread count, grouped into `Ready to Merge`, `Needs Attention`, `In Progress`, and `Drafts` with inline one-click actions (`Merge`, `Fix CI`, `Resolve`, `Address`, `Update`).
- **Split, lazy endpoints and runner calls.** `/git-center/pulls` serves the cross-repo queue; `/git-center/projects/:projectId/overview` loads project status, PRs, hygiene, and concurrency-limited thread workspaces (including cross-runtime threads via `git.threadWorkspaces`); `/git-center/projects/:projectId/commits` loads paginated history on demand (`git.commits` on live runners, with working message/SHA search in read-only GitHub mode). Runner status scans use `--untracked-files=normal` and concurrency limit 4.
- **PR-linked agent loops.** `fix_ci`, `address_reviews`, and `resolve_pr_conflicts` handoffs resume the existing non-archived thread linked to the pull request whenever the viewer can drive it, falling back to creating a new thread only when none exists. Unresolved review comments are rendered directly in the PR inspector.
- **Pruned local git plumbing.** Keep essential hybrid live operations (`fetch`, `pull`, `push`, `checkout`, `stage`, `unstage`, `discard`, `commit`, `conflict.abort`, `conflict.continue`, `worktree.prune`, `worktree.remove`, `branches.cleanup`) and remove manual branch creation/renaming/deletion, stash, reflog, merge, rebase, cherry-pick, revert, and reset UI/endpoints—users delegate those to agents.

## Consequences

- Read-only PR loading drops from ~66 GitHub API calls per snapshot to 1 GraphQL call per repository, and live overview no longer runs `git log` or scans 25 workspaces simultaneously with `-uall`.
- No backward compatibility is kept for the removed `/snapshot`, `/reflog`, or pruned `git.action` ops.
