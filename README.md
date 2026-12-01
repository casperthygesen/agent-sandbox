# agent-sandbox

Run Claude Code in a libkrun microVM that sees only the current git repository, reaches only an allowlist of hosts and never
holds the GitHub token. Based on
[Sandbox AI coding agents with microVMs on Fedora Linux](https://fedoramagazine.org/sandbox-ai-coding-agents-with-microvms-on-fedora-linux/).
The workflow is in [GUIDE.md](GUIDE.md).

## Install

Needs Fedora with `/dev/kvm`, `podman-compose` and `crun-krun` (libkrun 1.8 or newer), and on the host `sops`, `openssl`, `jq`,
`curl` and your age key.

```bash
git clone https://github.com/casperthygesen/agent-sandbox ~/src/agent-sandbox
ln -s ~/src/agent-sandbox/bin/agent-sandbox ~/.local/bin/agent-sandbox
```

## Use

Add `.agent-sandbox/config.env` to the repository (a normal clone, not a `git worktree`):

```bash
# sops-encrypted YAML with the GitHub App under data: app-id, installation-id, private-key.pem (values base64)
GITHUB_APP_SOPS=secrets/github-app.enc.yaml
# repositories the minted token is limited to (default: the repository's directory name)
GITHUB_REPOS=my-repo
# hosts to allow on top of defaults/managed-settings.json; "*.example.com" covers example.com too
EXTRA_DOMAINS="downloads.example.org *.docs.example.com"
```

An optional `.agent-sandbox/CLAUDE.md` adds project notes to the briefing Claude gets. Then, from the repository:

```bash
agent-sandbox          # build if needed, start the proxy, open a shell in the microVM; run `claude` there
agent-sandbox update   # pull this tool and refresh the images (new Claude Code, newer base image)
agent-sandbox reset    # delete the tool cache and the sandbox's Claude login
```

On first start the project's `mise.toml` tools are installed into a cached volume, which takes a few minutes.

### Optional kubeconfig

A file `kubeconfig` in `~/.local/share/agent-sandbox/files/<repository name>/` (created on first run, mode 0700) is mounted
read-only in the VM, and `KUBECONFIG` points at it. The API server's host must be in `EXTRA_DOMAINS`, since `kubectl` goes through
the proxy.

## How it works

- **Network.** The agent sits on an `internal` compose network with no route out. Its only peer is the
  [iron-proxy](https://github.com/paradigmxyz/iron-proxy) container, the only one with outbound access. The proxy allows the
  hosts in `allowedDomains` (the managed settings' plus `EXTRA_DOMAINS`) and rejects everything else, by name or by IP; a
  rejected host is logged in `podman logs agent-sandbox_proxy_1`. Containing the network this way is deliberate: libkrun's
  networking (TSI) bypasses network namespaces, so bubblewrap and Claude's own network sandbox cannot.
- **Token.** The VM has the placeholder `GH_TOKEN=proxy-gh-token`; the proxy swaps in the real token on requests to GitHub. The
  host mints it with `libexec/github-token`, limited to `GITHUB_REPOS`, and refreshes it every 30 minutes. The VM also gets the
  proxy's `ca.crt`, never its key.
- **Signed commits.** A GitHub App cannot register a signing key, so `git push` would leave commits unsigned. Claude publishes
  with `push-signed` instead: it recreates the branch's new commits through the GitHub API with the App's token (keeping file modes,
  deletions and symlinks), and GitHub signs them as the App's bot. The local branch is then moved onto the signed commits.
  Authors and dates of the local commits are not kept; `Co-Authored-By` trailers are.
- **Policy.** The managed settings and the briefing are generated per run from `defaults/` plus the project config, and mounted
  read-only at `/etc/claude-code/`.
- **Trust.** The agent can write `.agent-sandbox/`, so the launcher reads only the three keys above, validated, and asks
  again whenever `config.env` or `CLAUDE.md` change. Read the diff first: a changed `EXTRA_DOMAINS` widens what the next run
  can reach.

## Limits

- Your own shell in the VM has the same network as Claude: the proxy, nothing around it.
- `.git/hooks` is write-denied, but `.git/config` is not (git writes the upstream branch there), and a `core.fsmonitor` or
  `core.sshCommand` entry would run on the host the next time you use git there. Check `git config --local --list` after a session.
- `git push` still works and leaves commits unsigned; only the briefing steers Claude to `push-signed`. To enforce signatures, add
  a "Require signed commits" rule for the branches in GitHub.
- The VM has no age key, and no kubeconfig unless you provide one. The agent can read the kubeconfig: make it short-lived and read-only.
- The proxy re-signs HTTPS, so a tool must trust its CA. The entrypoint sets `SSL_CERT_FILE`, `GIT_SSL_CAINFO` and
  `NODE_EXTRA_CA_CERTS`; a tool with its own CA setting (Python's `requests`, `pip`) needs its variable added.
- A microVM is not a perfect boundary, see the [libkrun security model](https://github.com/containers/libkrun/discussions/538).
