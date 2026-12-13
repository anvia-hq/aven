# The project card is one height, with its threads in a column

Status: accepted. Supersedes in part 0275 (a card's height, its head, the runner's dot and a running thread's tile). Superseded by 0429. Decided 2026-12-12.

## Context

0275's cards were as tall as their threads, so a row of cards was ragged. The head crowded the runner, the repository and the branch onto one line and cut the repository name short. Threads hung off a timeline of hollow rings that did not line up with anything in the head, and green dots marked both an online runner and a running thread, which the owner found loud.

## Decision

- Cards in a row are one height (`min-h-56`, the grid stretches them). An empty card says "No threads yet" in its middle with a "Start a thread" link.
- The head is the tile, the name and the repository or folder with its mark (`GithubMark` or a folder). The `+` stays beside it.
- The threads sit in a column under the tile: each row's marker is centred under the tile and its title starts where the project's name starts. An idle thread is a small muted dot; a running one is a small muted spinner and the word `working`. No green.
- A footer holds the runner, the branch and `n more`. The runner is a computer icon and its name (`runner-status.tsx`), with `offline` after it when it is offline, `Any computer` with its own icon, and `Runner revoked` in the destructive colour.

## Consequences

- A row of cards reads as a grid, and the repository name has the head's full width.
- Whether a runner is online is said in words and an icon, not a colour.
