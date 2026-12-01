# Setup

Once per machine, then once per project.

## On the machine

You need Fedora on hardware with KVM (`ls /dev/kvm`), rootless podman, and libkrun 1.8 or newer (`rpm -q libkrun` after the
install below).

```bash
sudo dnf install podman-compose crun-krun jq git curl openssl tmux
```

Install the tool:

```bash
git clone https://github.com/casperthygesen/agent-sandbox ~/src/agent-sandbox
ln -s ~/src/agent-sandbox/bin/agent-sandbox ~/.local/bin/agent-sandbox
```

## For each project

1. **Create a GitHub App and give the sandbox its credentials.** The sandbox never holds your GitHub credentials; it uses a token
   minted from an App that you own. [github-app.md](github-app.md) walks through it for a first-time user.
2. **Add `.agent-sandbox/config.env`** to the repository (a normal clone, not a `git worktree`). Every key is optional, but the file
   must exist:

   ```bash
   # repositories the minted token is limited to (default: the repository's directory name)
   GITHUB_REPOS=my-repo
   # hosts to allow on top of defaults/managed-settings.json; "*.example.com" covers example.com too
   EXTRA_DOMAINS="downloads.example.org *.docs.example.com"
   # only if the GitHub App credentials are a sops-encrypted file inside the repository (a side note in github-app.md)
   # GITHUB_APP_SOPS=secrets/github-app.enc.yaml
   ```

   An optional `.agent-sandbox/CLAUDE.md` adds project notes to the briefing Claude gets.
3. **Start it** from the repository:

   ```bash
   agent-sandbox
   ```

   The first run asks you to accept the config, builds the images and installs the project's `mise.toml` tools, which takes a few
   minutes. Then run `claude` in the VM shell and log in once; the login is kept in a volume of its own, separate from your host's.

Next: [usage.md](usage.md).
