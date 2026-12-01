# How it works

## Network

The agent sits on an `internal` podman network with no route out. Its only peer is the
[iron-proxy](https://github.com/paradigmxyz/iron-proxy) container, the only one with outbound access. The proxy allows the hosts of
its allowlist (the defaults in `proxy/iron-proxy.json` plus `EXTRA_DOMAINS`) and rejects everything else, by name or by IP; a
rejected host is logged in `podman logs agent-sandbox-proxy`. Containing the network this way is deliberate: libkrun's networking
(TSI) bypasses network namespaces, so bubblewrap and Claude's own network sandbox cannot.

The proxy's allowlist is the only one: the managed settings list no domains, so Claude Code's own sandbox follows the permission
mode (hosts are allowed in `bypassPermissions`, the mode the settings default to) and the proxy decides.

`agent-sandbox allow` and `revoke` rewrite the allowlist in the proxy config, in place because the file is mounted, and then call
the proxy's management API to reload it. The API listens on the proxy container's loopback, so
the VM cannot reach it, and its key exists only in the proxy's environment. The launcher calls it through `podman exec`. A reload
with an invalid config is refused and the running allowlist stays. Hosts added for one run are dropped at the next start; saved
hosts are kept outside the repository, so the agent cannot edit them. Only the sandbox of the same project can be changed: the
proxy container is labelled with the project.

## Token

The VM has the placeholder `GH_TOKEN=proxy-gh-token`; the proxy swaps in the real token on requests to GitHub. The host mints it
with `libexec/github-token` from the App ([github-app.md](github-app.md)), limited to `GITHUB_REPOS`, and refreshes it every
30 minutes. The VM also gets the proxy's `ca.crt`, never its key.

## Signed commits

A GitHub App cannot register a signing key, so `git push` would leave commits unsigned. Claude publishes with `push-signed`
instead: it recreates the branch's new commits through the GitHub API with the App's token (keeping file modes, deletions and
symlinks), and GitHub signs them as the App's bot. The local branch is then moved onto the signed commits. Authors and dates of the
local commits are not kept; `Co-Authored-By` trailers are.

## Policy

The managed settings and the briefing are generated per run from `defaults/` plus the project config, and mounted read-only at
`/etc/claude-code/`, so the agent cannot edit its own policy.

## Trust

The agent can write `.agent-sandbox/`, so the launcher reads only the three keys of `config.env`, validated, and asks again whenever
`config.env` or `CLAUDE.md` change. Read the diff first: a changed `EXTRA_DOMAINS` widens what the next run can reach.

## Limits

- Your own shell in the VM has the same network as Claude: the proxy, nothing around it.
- `.git/hooks` is write-denied, but `.git/config` is not (git writes the upstream branch there), and a `core.fsmonitor` or
  `core.sshCommand` entry would run on the host the next time you use git there. Check `git config --local --list` after a session.
- `git push` still works and leaves commits unsigned; only the briefing steers Claude to `push-signed`. To enforce signatures, add a
  "Require signed commits" rule for the branches in GitHub.
- The VM has no GitHub App credentials, and no kubeconfig unless you provide one ([kubectl.md](kubectl.md)).
- The proxy re-signs HTTPS, so a tool must trust its CA. The entrypoint sets `SSL_CERT_FILE`, `GIT_SSL_CAINFO` and
  `NODE_EXTRA_CA_CERTS`; a tool with its own CA setting (Python's `requests`, `pip`) needs its variable added.
- A microVM is not a perfect boundary, see the [libkrun security model](https://github.com/containers/libkrun/discussions/538).
