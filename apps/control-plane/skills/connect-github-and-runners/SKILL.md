---
name: connect-github-and-runners
description: Connect GitHub to Aven, add a project (a folder or a repository), add or fix a runner (the machine that runs agents), and use aven doctor and aven update. Use when the user cannot add a project, Connect GitHub or Ship is off or failing, an agent never starts, a runner shows offline, or Aven needs updating.
---

# GitHub and runners

## The pieces

- **GitHub App**: Aven reads repositories through a GitHub App installation, and asks each person to connect their own GitHub account so that `git` and `gh` in their sandbox act as them. The platform's owner creates the app once, in **Settings > Installation**, with GitHub's manifest flow, and workspace members connect accounts in **Settings > Overview (Workspace)**.
- **Project**: a folder on a runner's computer, added from **Add project** on the Projects page (its Repository tab has the runner clone a GitHub repository into its own repos folder), or a repository on GitHub, which any computer can run and which Aven Cloud needs. Every thread belongs to one and works in its own clone of it, on a branch `aven/<thread id prefix>`.
- **Runner** (Settings > Runtimes): a machine with Docker and git that connects out to Aven and hosts a sandbox for each thread and each bot. A server installed with `aven install` has one on its own machine.

## Adding a project

**Add project** on the Projects page has three tabs. **GitHub** takes a repository the Aven app can reach, or makes a new one (`New repository`: a name and private or public; Aven creates it on GitHub with a README, adds it to the app's installation if that installation only reaches chosen repositories, and adds it as the project). It is the only tab that needs no computer, which is what Aven Cloud uses. **Folder** and **Clone** take a computer: a folder it serves, or a repository (`owner/name`, an https address or `git@host:owner/name`) that the computer clones itself with the git sign-in it already has, so a private repository needs that sign-in on the computer, and a failed clone says so.

Making a GitHub repository needs the app's Administration permission, which the platform owner approves on GitHub once; until then the dialog says so and offers the installation's settings link. The new-thread page's project menu offers the same "New repository" for a cloud computer.

A person who will ship pull requests also connects **their own** GitHub account, from the Ship button (**Connect GitHub to ship**), so that commits and `gh` in their sandbox are theirs. The app needs write access to **contents** and **pull requests** for that: GitHub asks the app's owner to approve it when it changes.

## Why Ship is off or refused

- Off with a tooltip: the repository has no `.aven/ship.md` yet. Read `setup-ship`.
- "Connect GitHub to ship": the person's account is not connected.
- Refused with a 409: the app has not been approved for write access, or the person cannot push to the repository. Check their access on GitHub.

## Runners

- Add one in **Settings > Runtimes**: it gives a **token once**. On the machine: `aven runner install --url <address of Aven> --token <token>`. It checks Docker and git, pulls the sandbox image and installs a service that keeps it connected.
- `aven doctor` checks Docker, git, the server and the runner, and warns about plain HTTP open to a network and open sign-ups. Run it first when something does not start.
- **A runner that shows offline**: is the machine awake, is the service running (`aven doctor`), can it reach Aven's address, was the token revoked or rotated (then add a new runner).
- **"Unsupported runtime version"**: the runner and the server speak different versions. Run `aven update` on the runner's machine.
- `aven update` downloads the latest release, then updates the server (compose file, missing settings, images) and the runner (the sandbox image, a restart) on that machine. Say what it will do and let the person run it: it restarts things.

You run inside a sandbox: you cannot run `aven` for the person on their machine. Tell them the exact command and what to look for in its output.
