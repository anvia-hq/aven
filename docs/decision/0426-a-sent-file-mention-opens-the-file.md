# A sent file mention opens the file

Status: accepted. Decided 2026-12-12.

## Context

A file mentioned with `@` showed as a chip in the sent message, but to look at the file a person had to open the Files panel and find it in the tree.

## Decision

- In a sent or queued message, a file mention is a button: it opens the Files panel with that file as the active tab. A folder or skill mention, and every chip in the composer, stays text. In a split view, which has no side panels, it stays text too.
- The Files panel's state (`expanded`, `open`, `active`, `treeShown`) is one jotai atom per thread (`files/atoms/explorer-atom.ts`), stored under the same `aven.files.<thread>` key as before, so the panel and the chip share it. `useOpenInExplorer` only writes it, so the thread pane does not re-render when the panel changes. The atoms and the stored keys are forgotten when the person changes.
- `ThreadPane` passes the opener down through `OpenFileContext` (`threads/hooks/use-open-file.ts`), because the chips are rendered by the markdown renderer and not by components that take props from the pane.
- A chip, button or not, sits on the line's baseline: it is inline text with its icon nudged to the text's middle, not an inline-flex box.

## Consequences

- Copying a sent message still copies the file path (`select-text` on the button).
