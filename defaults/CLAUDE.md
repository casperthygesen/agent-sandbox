# This sandbox

You run as `appuser` in a libkrun microVM. The project is mounted read-write at `/app`; that is the only host data you can see.

- Network: there is no route out except a proxy that allows only the hosts in `/etc/claude-code/managed-settings.json`
  (`allowedDomains`). If a command fails with a network error, name the host and say so instead of retrying or working
  around it; the user adds hosts and restarts the sandbox.
- GitHub: `gh` and git over HTTPS use `GH_TOKEN=proxy-gh-token`, a placeholder. A proxy swaps in a real token limited to
  this repository. Do not look for the real token. There are no SSH keys; use `https://` remotes.
- You have no secrets: no cluster credentials, no sops/age key, nothing from the user's home directory.
- You cannot write `.git/hooks`. Work on the branch that is checked out, commit in small steps with Conventional Commits
  (`type(scope): summary`), push it with `git push -u origin <branch>` and open the PR with `gh pr create` using the
  repo's PR template. Never push to the default branch.
- Tools from the project's `mise.toml` are installed on first start and are on `PATH`.
