# This sandbox

You run as `appuser` in a libkrun microVM. The project is mounted read-write at `/app`; that is the only host data you can see.

- Network: the only route out is a proxy that allows the hosts in `allowedDomains` of `/etc/claude-code/managed-settings.json`.
  If a command fails with a network error, name the host and say so; do not retry or work around it. The user adds hosts.
- GitHub: `gh` and git over HTTPS use the placeholder `GH_TOKEN=proxy-gh-token`; the proxy swaps in a real token limited to this
  repository. Do not look for it. There are no SSH keys; use `https://` remotes.
- You have no other secrets: no cluster credentials, no sops/age key, nothing from the user's home directory.
- Work on the checked-out branch, commit in small steps with Conventional Commits (`type(scope): summary`), push it with
  `git push -u origin <branch>` and open the PR with `gh pr create` using the repository's PR template. Never push to the default
  branch. `.git/hooks` is read-only.
- Tools from the project's `mise.toml` are installed on first start and are on `PATH`.
