# agent-sandbox

Run Claude Code in a libkrun microVM (own kernel, behind KVM) with only the current git repository mounted, and
a GitHub token the VM never sees. Based on
[Sandbox AI coding agents with microVMs on Fedora Linux](https://fedoramagazine.org/sandbox-ai-coding-agents-with-microvms-on-fedora-linux/).
See [GUIDE.md](GUIDE.md) for the workflow (tmux, review, stopping).

## Install

Needs Fedora with `/dev/kvm`, `podman-compose`, `crun-krun` (libkrun >= 1.8), and on the host `sops`, `openssl`, `jq`, `curl`
and your age key.

```bash
git clone https://github.com/cthtrifork/agent-sandbox ~/src/agent-sandbox
ln -s ~/src/agent-sandbox/bin/agent-sandbox ~/.local/bin/agent-sandbox
```

## Use it in a project

Add `.agent-sandbox/config.env` to the repository (use a normal clone, not a `git worktree`):

```bash
# sops-encrypted YAML with the GitHub App under data: app-id, installation-id and private-key.pem (values base64)
GITHUB_APP_SOPS=k8s/apps/claude-system/claude-github-app.enc.yaml
# repositories the minted token is limited to (default: the repository's directory name)
GITHUB_REPOS=talos-gitops
# extra hosts Claude's sandbox may reach, on top of defaults/managed-settings.json
EXTRA_DOMAINS="dl.k8s.io get.helm.sh *.fluxcd.io"
```

and optionally `.agent-sandbox/CLAUDE.md` with notes for Claude about the project. Then:

```bash
cd ~/src/<project>
agent-sandbox            # build if needed, start the token proxy, open a shell in the microVM
claude                   # inside; log in once, the login lives in the agent-sandbox-claude volume
agent-sandbox reset      # drop the shared tool cache and the sandbox login
```

`mise install` runs on first start from the project's `mise.toml`.

## Trust

The agent can write to the repository, including `.agent-sandbox/`, so the launcher never executes that config. It
parses only the keys above, with a strict character set, and asks again ("Trust this configuration?") whenever
`config.env`, `CLAUDE.md` or `prepare` differ from what you last accepted. Read the diff before saying yes: a changed `EXTRA_DOMAINS`
widens what the next run can reach.

## Project hook (optional)

A project can ship `.agent-sandbox/prepare`, a bash script the launcher runs **on your host** (in the project directory,
after you trusted it) before the sandbox starts. This is how a project adds what only it knows, for example short-lived
credentials; this tool knows nothing about any particular system. The script gets `AGENT_SANDBOX_PROJECT`,
`AGENT_SANDBOX_RUN_DIR` and `AGENT_SANDBOX_FILES`, and may write:

| Output | Effect |
| --- | --- |
| `$AGENT_SANDBOX_FILES/*` | files, mounted read-only at `/etc/agent-sandbox/` in the VM |
| `$AGENT_SANDBOX_RUN_DIR/extra-domains` | one allowed domain per line, added to Claude's allowlist |
| `$AGENT_SANDBOX_RUN_DIR/vm.env` | `KEY=VALUE` lines for the VM's environment |

A non-zero exit stops the launch. The launcher validates every line: domains must look like domains, env keys are upper case,
values use a safe character set, and `PATH`, `LD_*`, `HOME`, `*_PROXY`, `GH_TOKEN`, `GIT_*`, `NODE_*`, `SSL_*`, `CLAUDE*` and
`ANTHROPIC*` cannot be set. Everything the hook wrote is deleted when the sandbox exits.

Because the hook runs with your permissions and the agent can edit the repository, it is part of the trust check: the
launcher prints it and asks again whenever it changes. Read it before answering yes.

## How it works

- `image/`: the agent image (Fedora, Claude, mise, tmux, bubblewrap). The managed settings and the briefing are generated
  per run from `defaults/` plus the project config and mounted read-only at `/etc/claude-code/`.
- `proxy/`: an [iron-proxy](https://github.com/paradigmxyz/iron-proxy) sidecar on the host network (`127.0.0.1:8080`). The VM
  sends a placeholder `GH_TOKEN`; the proxy swaps in the real token on requests to GitHub. The VM gets only the proxy's `ca.crt`.
- `libexec/github-token`: decrypts the App with your age key, mints an installation token limited to `GITHUB_REPOS` and
  refreshes it every 30 minutes.
- Egress is enforced by Claude Code's sandbox (`allowedDomains`, blocked hosts refused), which tunnels allowed connections
  through iron-proxy.

## Not done yet (do not treat this as a hard boundary until it is)

- **Untested end to end.** Verified so far: the proxy swap, rotation and TLS re-signing against the real binary, and the
  launcher's config parsing, trust check and file generation. Not yet run: the images, the microVM, bubblewrap inside it,
  and the VM reaching the proxy on the host's `127.0.0.1:8080` (assumes libkrun's TSI shares the host network).
- **Docs-only assumption:** Claude's sandbox proxy chains to `HTTPS_PROXY`; whether `NO_PROXY` exempts Claude's own traffic is undocumented.
- **`.git` is mostly writable.** `.git/hooks` is write-denied, but `.git/config` is not (`git push -u` needs it), and a
  `core.fsmonitor` or `core.sshCommand` entry would run on the host the next time you use git there. Review
  `git config --local --list` after a session.
- **One sandbox at a time** (the proxy uses a fixed host port).
- No published images yet (they are built locally on first run).
- microVMs are not a perfect boundary, see the [libkrun security model](https://github.com/containers/libkrun/discussions/538).
