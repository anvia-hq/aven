# Aven

[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

**Cloud agents that run on your own machines, with your own API keys.**

Aven is a self-hosted platform for AI coding agents. Describe a task in a thread and an agent works
in a folder on one of your machines, with a terminal and the tools already there, then opens the
pull request as you. The server, the machines the agents run on and the model keys are yours.

- Runs on your laptop, a build machine or a VM, on the machine itself, in the folders you give it. Nothing is isolated, so use machines you own.
- Bring your own OpenAI, Anthropic, Azure OpenAI or OpenAI-compatible key. It stays encrypted on your server.
- One server, any number of machines: add a runner with one command.
- Aven Cloud runs a thread in a cloud sandbox of its own, with no setup for the person using it. It is off until the platform owner chooses a sandbox platform (boat.dev, lizard.build, Sprites, or Fleet) and gives its key in Settings > Sandbox, and the sandbox has to reach the server at a public address (or an operator-allowlisted address for Fleet).

## Install

macOS or Linux, with nothing installed beforehand (on Windows, use WSL2):

```sh
curl -fsSL https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh | bash
```

It installs what is missing (git, and Docker for the server, after asking), the `aven` command, the server and a
runner on this machine, and opens Aven in your browser. Create your account, follow the setup checklist (add a model provider, connect GitHub if you want PRs, pick a project) and start a thread. Update later with `aven update`.

On a VM or server others can reach (HTTPS with automatic certificates, sign-ups closed until you invite people):

```sh
curl -fsSL https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh | bash -s -- \
  --domain aven.example.com --owner-email you@example.com
```

For a private network (Tailscale, WireGuard, VPN) pass `--bind <ip> --owner-email you@example.com` instead. You can also expose an existing local install later by re-running `aven install` with those flags. See [Cloud](docs/guides/cloud.md) for firewall and proxy details.

To connect another computer or VM as a **runner only** (no Docker needed; create a token in **Settings > Runtimes**):

```sh
curl -fsSL https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh | bash -s -- \
  --runner --url https://aven.example.com/api --token avrt_...
```

Add `--dir /path/to/code` to limit which folders the runner serves (defaults to its home folder).

## Install with an agent

Paste this to a coding agent (Claude Code, Codex) on the machine you want to set up:

> Install Aven from https://github.com/anvia-hq/aven. **Control plane** (the server, plus a runner on this machine): run `curl -fsSL https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh | bash`, answer its prompts (for a server others can reach, add `--domain <host> --owner-email <email>`), then run `aven doctor` and fix anything not `ok`. **Runner only** (another machine that runs the agents): ask me for the server's address and a runner token (Settings > Runtimes > create a runner), then run `curl -fsSL https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh | bash -s -- --runner --url <address>/api --token <token>` and `aven doctor`. To choose which folders a runner works in, add `--dir <folder>` to the runner command (its home by default). Never print or commit the token, and stop and ask me if git (or Docker, on the server) cannot be installed.

## Docs

- [Self-hosting](docs/guides/self-hosting.md): how it works, your own domain, more runners, updating, backup
- [Cloud](docs/guides/cloud.md): a server others can reach, HTTPS, who can connect
- [Connect GitHub](docs/guides/connect-github.md)
- [Troubleshooting](docs/guides/troubleshooting.md)
- [The `aven` command](docs/guides/cli.md)

## Development

Bun workspace monorepo; read [AGENTS.md](AGENTS.md) first, and `docs/` for rules and decisions.

```sh
bun install
createdb aven
cp .env.example .env     # then fill it in, with AVEN_RUNTIME_HOME=<this checkout>/.aven/runtime
bun run dev
```

How installs and releases work: [docs/decision/0073](docs/decision/0073-install-and-update-with-a-script.md),
[0074](docs/decision/0074-the-github-app-is-created-from-the-platform.md) and
[docs/rules/0005-releasing.md](docs/rules/0005-releasing.md).

## License

Licensed under the Apache License 2.0. See [LICENSE](LICENSE).

## Trademarks

"Aven" and the Anvia name and logos are trademarks of Anvia. The Apache License does not grant permission to use them; forks must use a different name and branding.

## Contributing

Outside contributions are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).
