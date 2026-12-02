# agent-sandbox

Let an AI coding agent work on your repository unattended, with the guardrails enforced outside the agent. Claude Code runs in a
libkrun microVM that sees only the current git repository, reaches only the hosts you allow and never holds your GitHub credentials.
Based on
[Sandbox AI coding agents with microVMs on Fedora Linux](https://fedoramagazine.org/sandbox-ai-coding-agents-with-microvms-on-fedora-linux/).

![agent-sandbox in use](docs/demo.gif)

## The problem

An agent is most useful when it runs unattended, and that means no approval prompts. Then everything it can reach is exposed: your
files, SSH keys and cloud credentials, your GitHub token, the whole internet. A prompt injection in a web page or a malicious
dependency can steer it to use all of that, and asking an agent to behave is not a control.

## What it does about it

| Risk | Control |
| --- | --- |
| Reading your files and secrets | The agent runs in a microVM with its own kernel. Only the repository is mounted: no home directory, SSH keys or cloud credentials. |
| Sending code out, or pulling in something hostile | The VM has no route out except a proxy that allows only the hosts you list, by name or by IP. The network enforces it, not the agent. |
| Leaking your GitHub token | The VM holds a placeholder. The proxy swaps in the real token on requests to GitHub. The token lasts one hour and reaches only the repositories you name. |
| Pushing where it should not | Pushes come from your own GitHub App, not from you, so GitHub can apply different rules to it. A ruleset can require a pull request for `main`, which you can bypass and the App cannot. The App also holds only the permissions you grant. |
| Changes you cannot tell apart | Commits are created through the GitHub API, which signs them as the App's bot: agent work shows as Verified and is separate from yours in history and audit logs. |
| Weakening its own limits | Its policy is mounted read-only, and a changed project config needs your confirmation before the next run. |

## The value

- Run agents unattended and review the result as a pull request, instead of approving every command.
- Guardrails that do not depend on the agent complying: the network, the credentials and GitHub's own rules enforce them.
- A small blast radius: one repository, a short list of hosts, a one-hour token.
- Agent changes are separable in branch rules, history and audit logs, because they come from the App.
- Nothing to operate: one GitHub App, and a launcher on the machine.

It is a containment layer, not a guarantee; [docs/how-it-works.md](docs/how-it-works.md) lists what it does not cover.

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
| [docs/github-app.md](docs/github-app.md) | creating the GitHub App and giving the sandbox its credentials, for first-time users |
| [docs/usage.md](docs/usage.md) | letting Claude build a feature, commands, troubleshooting |
| [docs/how-it-works.md](docs/how-it-works.md) | the network, the token, signed commits, trust and limits |
| [docs/kubectl.md](docs/kubectl.md) | optional: giving Claude a kubeconfig |
