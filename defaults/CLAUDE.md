# This sandbox

You run as `appuser` in a libkrun microVM. The project is mounted read-write at `/app`; that is the only host data you can see.

- Network: the only route out is a proxy that allows a short list of hosts (GitHub, Anthropic, the package registries) and refuses
  the rest with a 403. If a command fails with a network error, name the host and say so; do not retry or work around it. The user adds hosts with
  `agent-sandbox allow <host>` on their machine.
- GitHub: `gh` and git over HTTPS use the placeholder `GH_TOKEN=proxy-gh-token`; the proxy swaps in a real token limited to this
  repository. Do not look for it. There are no SSH keys; use `https://` remotes.
- You have no other secrets: nothing from the user's home directory, and cluster access only if `KUBECONFIG` is set.
- Work on the checked-out branch and commit in small steps with Conventional Commits (`type(scope): summary`). Publish the
  commits with `push-signed`, not `git push`: it recreates them through the GitHub API, so GitHub signs them (it refuses the
  default branch). Then open the PR with `gh pr create` using the repository's PR template. `.git/hooks` is read-only.
- Tools from the project's `mise.toml` are installed on first start and are on `PATH`.
