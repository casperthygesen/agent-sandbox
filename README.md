# agent-sandbox

Run Claude Code in a libkrun microVM that sees only the current git repository, reaches only an allowlist of hosts and never holds
your GitHub credentials. Based on
[Sandbox AI coding agents with microVMs on Fedora Linux](https://fedoramagazine.org/sandbox-ai-coding-agents-with-microvms-on-fedora-linux/).

- The VM has no route to the internet except a proxy that allows only the hosts you list.
- GitHub access is a short-lived token that stays on the host and in the proxy; the VM holds a placeholder.
- Commits are published through the GitHub API, so GitHub signs them as your App's bot.
- The policy Claude runs under is mounted read-only, so it cannot edit it.

## Quick start

On a machine with KVM and a krun-capable podman (Fedora packages it; see [docs/setup.md](docs/setup.md) for other distributions):

```bash
git clone https://github.com/casperthygesen/agent-sandbox ~/src/agent-sandbox
ln -s ~/src/agent-sandbox/bin/agent-sandbox ~/.local/bin/agent-sandbox

cd ~/src/my-project      # after the one-time project setup, see docs/setup.md
agent-sandbox            # a shell in the microVM; run `claude` there
```

## Documentation

| | |
| --- | --- |
| [docs/setup.md](docs/setup.md) | the machine and the project: requirements, install, `config.env`, first run |
| [docs/github-app.md](docs/github-app.md) | creating the GitHub App and its encrypted secret, for first-time users |
| [docs/usage.md](docs/usage.md) | letting Claude build a feature, commands, troubleshooting |
| [docs/how-it-works.md](docs/how-it-works.md) | the network, the token, signed commits, trust and limits |
| [docs/kubectl.md](docs/kubectl.md) | optional: giving Claude a kubeconfig |
