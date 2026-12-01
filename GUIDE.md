# Guide: let Claude build a feature in the sandbox

The use case: you have a project checked out locally, you want Claude to implement a feature on a branch, unattended,
without it touching anything but that checkout. Setup, the project config and limits are in [README.md](README.md).

## One-time

Install the launcher and add `.agent-sandbox/config.env` to the project, see the README.

Use a normal clone, not a `git worktree`: a worktree's `.git` is a file pointing outside the checkout, and only the
checkout is mounted, so git would not work inside the sandbox.

## Run a feature

1. **Prepare the branch on the host.** The sandbox works on whatever is checked out.
   ```bash
   cd ~/src/<project>
   git switch -c feat/my-feature origin/main
   ```
2. **Start the sandbox inside a host tmux**, so closing your terminal does not stop the VM:
   ```bash
   tmux new -s sandbox      # on the host
   agent-sandbox               # build on first run, then a shell in the microVM
   ```
3. **Inside the VM, start Claude in its own tmux** (first run: `claude` asks you to log in once, the login is kept in the
   `agent-sandbox-claude` volume):
   ```bash
   tmux new -s work
   claude
   ```
   Give it the task: what to build, which files or apps it touches, how to validate (for example "run
   `flux-schema validate` and `kustomize build` on what you change"), and "commit in small Conventional Commits, push the
   branch and open a PR". It runs without approval prompts; the sandbox is the boundary.
4. **Leave it running.** Detach with `Ctrl-b d` (inside the VM), and detach the host session with `Ctrl-b d` again.
   Come back with `tmux attach -t sandbox` on the host, then `tmux attach -t work` in the VM.
5. **Review on the host.** The branch is already in your checkout, so use your own tools:
   ```bash
   git log --oneline origin/main..HEAD
   git diff origin/main...HEAD
   ls -la .git/hooks; git config --local --list     # nothing the agent should not have added
   ```
   Check the PR on GitHub the same way you would a colleague's.
6. **Stop.** `exit` the VM shell. The proxy stops and the VM is removed. Your repo changes stay; `agent-sandbox reset` also
   drops the tool cache and the sandbox's Claude login.

## tmux in 30 seconds

| Keys | Does |
| --- | --- |
| `tmux new -s name` | new named session |
| `Ctrl-b d` | detach, leave it running |
| `tmux attach -t name` | reattach (`tmux ls` lists sessions) |
| `Ctrl-b c` / `Ctrl-b n` | new window / next window (open one for `git log`, `gh pr checks`) |
| `Ctrl-b [` | scroll back (`q` to leave) |

## What Claude can and cannot do

- **Can:** edit the checkout, run the repo's offline tools (mise installs them from `mise.toml` on first start), commit, push
  the branch and open a PR. The GitHub token is limited to this repository and never enters the VM.
- **Cannot:** reach the cluster, decrypt sops files (no age key), read your home directory, write `.git/hooks`, or reach
  hosts outside the allowlist (`defaults/managed-settings.json` plus `EXTRA_DOMAINS`). A command that needs one fails with a network error, in your own shell too (see the proxy log for the host name).
- **A host is missing:** add it to `EXTRA_DOMAINS` in the project's `.agent-sandbox/config.env`, then restart the sandbox (the launcher asks you to trust the changed config).

## When something fails

| Symptom | Likely cause |
| --- | --- |
| `crun-krun is not installed` | the image with it is not on your machine yet (`rpm -q crun-krun`) |
| Claude refuses to start, sandbox unavailable | bubblewrap cannot run in the VM; see the note in the README |
| `gh` or git push gets 401 | the proxy is not swapping the token: `podman logs the proxy container (`podman ps`)` |
| `x509` certificate errors for GitHub | the proxy CA is not trusted in the VM (`update-ca-trust` output at start) |
| `mise install` warnings | a download host is not in `allowedDomains` |
