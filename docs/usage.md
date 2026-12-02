# Usage

Have Claude implement a feature on a branch of a local checkout, unattended. Set the machine and the project up first:
[setup.md](setup.md).

## A feature, step by step

1. **Prepare the branch on the host.** The sandbox works on whatever is checked out.
   ```bash
   git switch -c feat/my-feature origin/main
   ```
2. **Start the sandbox inside a host tmux**, so closing the terminal does not stop the VM:
   ```bash
   tmux new -s sandbox
   agent-sandbox
   ```
3. **In the VM, run `claude` inside tmux.** Say what to build, how to validate (the project's linters or validation script) and to
   commit in small Conventional Commits, publish them with `push-signed` and open a PR. There are no approval prompts; the network
   and the mounts are the boundary.
   ```bash
   tmux new -s work
   claude
   ```
4. **Detach and come back.** `Ctrl-b d` leaves it running; `tmux attach -t work` in the VM and `tmux attach -t sandbox` on the host
   return to it.
5. **Review on the host.** The branch is in your checkout:
   ```bash
   git log --oneline origin/main..HEAD
   git diff origin/main...HEAD
   git config --local --list     # nothing the agent should not have added
   ```
   Review the PR on GitHub as you would a colleague's.
6. **Exit the VM shell.** The proxy stops and the VM is removed; the changes stay in your checkout.

## Commands

```bash
agent-sandbox          # build if needed, start the proxy, open a shell in the microVM
agent-sandbox --quiet  # the same, with the image build log shown only if the build fails
agent-sandbox update   # pull this tool and refresh the images (new Claude Code, newer base image)
agent-sandbox reset    # delete the tool cache and the sandbox's Claude login
```

From another terminal on the host, in the project, while the sandbox runs:

```bash
agent-sandbox pending                 # hosts the proxy refused, most requests first
agent-sandbox allow example.com       # for this run: the proxy reloads, no restart
agent-sandbox allow --save example.com  # for every start, kept outside the repository
agent-sandbox allowed                 # every allowed host and where it comes from
agent-sandbox revoke example.com      # take it back
```

`allow` takes names and IPs, and `*.example.com` for every subdomain, which asks for confirmation (`--yes` skips it). Hosts from the
project's `config.env` and the defaults are changed in those files, not here. Saved hosts are in
`~/.local/share/agent-sandbox/allow/<repository>`, which the VM cannot see.

## Check the network

In the VM shell, the first should print an HTTP code and the second fail with `CONNECT tunnel failed, response 403`:

```bash
curl -sS -m 10 -o /dev/null -w '%{http_code}\n' https://api.github.com
curl -sS -m 10 -o /dev/null -w '%{http_code}\n' https://example.com
```

## When something fails

| Symptom | Likely cause |
| --- | --- |
| `krun is not available` | podman's runtime lacks libkrun support, or libkrun is not installed ([setup.md](setup.md)) |
| `CONNECT tunnel failed, response 403` for a host you need | not on the allowlist: find it as `"action":"reject"` in `podman logs agent-sandbox-proxy`, add it to `EXTRA_DOMAINS` |
| `push-signed` or `git push` gets 401 or 403 | the token is not swapped, or the App has no write access to the repository ([github-app.md](github-app.md)) |
| `UnknownIssuer` or `self-signed certificate` | a tool ignores the CA bundle the entrypoint sets up; a start-up warning says if the CA file is missing |
| Claude refuses to start | its sandbox cannot create namespaces in the VM; the error says why |
