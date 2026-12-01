# agent-sandbox

Run Claude Code in a libkrun microVM (own kernel, behind KVM) with only the current git repository mounted, and
a GitHub token the VM never sees. Based on
[Sandbox AI coding agents with microVMs on Fedora Linux](https://fedoramagazine.org/sandbox-ai-coding-agents-with-microvms-on-fedora-linux/).
See [GUIDE.md](GUIDE.md) for the workflow (tmux, review, stopping).

## Install

Needs Fedora with `/dev/kvm`, `podman-compose`, `crun-krun` (libkrun >= 1.8), and on the host `sops`, `openssl`, `jq`, `curl`
and your age key.

```bash
git clone https://github.com/casperthygesen/agent-sandbox ~/src/agent-sandbox
ln -s ~/src/agent-sandbox/bin/agent-sandbox ~/.local/bin/agent-sandbox
```

## Use it in a project

Add `.agent-sandbox/config.env` to the repository (use a normal clone, not a `git worktree`):

```bash
# Kubernetes-style Secret, sops-encrypted, with data.app-id, data.installation-id and data.private-key.pem
GITHUB_APP_SOPS=k8s/apps/claude-system/claude-github-app.enc.yaml
# repositories the minted token is limited to (default: the repository's directory name)
GITHUB_REPOS=talos-gitops
# extra hosts the sandbox may reach, on top of defaults/managed-settings.json
EXTRA_DOMAINS="dl.k8s.io get.helm.sh *.fluxcd.io"
```

and optionally `.agent-sandbox/CLAUDE.md` with notes for Claude about the project. Then:

```bash
cd ~/src/<project>
agent-sandbox            # build if needed, start the token proxy, open a shell in the microVM
claude                   # inside; log in once, the login lives in the agent-sandbox-claude volume
agent-sandbox update     # pull this tool and refresh the images (new Claude Code); the package layer stays cached
agent-sandbox reset      # drop the shared tool cache and the sandbox login
```

`mise install` runs on first start from the project's `mise.toml`.

## Trust

The agent can write to the repository, including `.agent-sandbox/`, so the launcher never executes that config. It
parses only the three keys above, with a strict character set, and asks again ("Trust this configuration?") whenever
`config.env` or `CLAUDE.md` differ from what you last accepted. Read the diff before saying yes: a changed `EXTRA_DOMAINS`
widens what the next run can reach.

## How it works

- `image/`: the agent image (Fedora, Claude, mise, tmux, bubblewrap). The managed settings and the briefing are generated
  per run from `defaults/` plus the project config and mounted read-only at `/etc/claude-code/`.
- `proxy/`: an [iron-proxy](https://github.com/paradigmxyz/iron-proxy) sidecar on the compose network (`proxy:8080`). The VM
  sends a placeholder `GH_TOKEN`; the proxy swaps in the real token on requests to GitHub. The VM gets only the proxy's `ca.crt`.
- `libexec/github-token`: decrypts the App with your age key, mints an installation token limited to `GITHUB_REPOS` and
  refreshes it every 30 minutes.
- Egress is enforced by the network, not by Claude's sandbox: the agent sits on an `internal` compose network with no route
  out, and its only peer is the proxy, which holds the allowlist (the managed settings' `allowedDomains` plus `EXTRA_DOMAINS`)
  and rejects everything else, by name or by raw IP. The proxy is the only container with outbound access. libkrun's
  networking (TSI) bypasses network namespaces, so bubblewrap and Claude's own network sandbox cannot isolate the network
  inside the VM (measured: `curl` inside `bwrap --unshare-net` still got a 200).
- A host the allowlist lacks shows up as `"action":"reject"` with its name in `podman logs agent-sandbox_proxy_1`.

## Not done yet (do not treat this as a hard boundary until it is)

- **Untested end to end.** Verified so far: the proxy swap, rotation and TLS re-signing against the real binary, and the
  launcher's config parsing, trust check and file generation; in the microVM: the proxy, its CA, the token swap and the tool
  install. The internal network plus allowlist is verified with plain containers, not yet inside the microVM.
- **No cluster access.** Planned: read-only credentials.
- **`.git` is mostly writable.** `.git/hooks` is write-denied, but `.git/config` is not (`git push -u` needs it), and a
  `core.fsmonitor` or `core.sshCommand` entry would run on the host the next time you use git there. Review
  `git config --local --list` after a session.
- No CI, no published images, no Renovate yet.
- microVMs are not a perfect boundary, see the [libkrun security model](https://github.com/containers/libkrun/discussions/538).
