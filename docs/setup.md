# Setup

Once per machine, then once per project.

## On the machine

You need Fedora on hardware with KVM (`ls /dev/kvm`), rootless podman, and libkrun 1.8 or newer (`rpm -q libkrun` after the
install below).

```bash
sudo dnf install podman-compose crun-krun age jq git curl openssl tmux
```

`sops` is not in the Fedora repositories. Download the release binary and check it against the checksums on the
[release page](https://github.com/getsops/sops/releases):

```bash
curl -fsSL -o ~/.local/bin/sops https://github.com/getsops/sops/releases/download/v3.13.3/sops-v3.13.3.linux.amd64
chmod +x ~/.local/bin/sops
```

Install the tool:

```bash
git clone https://github.com/casperthygesen/agent-sandbox ~/src/agent-sandbox
ln -s ~/src/agent-sandbox/bin/agent-sandbox ~/.local/bin/agent-sandbox
```

## For each project

1. **Create the GitHub App and its encrypted secret.** The sandbox never holds your GitHub credentials; it uses a token minted from an
   App that you own. Follow [github-app.md](github-app.md) if you do not have one yet.
2. **Add `.agent-sandbox/config.env`** to the repository (a normal clone, not a `git worktree`):

   ```bash
   # sops-encrypted YAML with the GitHub App, see github-app.md
   GITHUB_APP_SOPS=secrets/github-app.enc.yaml
   # repositories the minted token is limited to (default: the repository's directory name)
   GITHUB_REPOS=my-repo
   # hosts to allow on top of defaults/managed-settings.json; "*.example.com" covers example.com too
   EXTRA_DOMAINS="downloads.example.org *.docs.example.com"
   ```

   Only `GITHUB_APP_SOPS` is required, and the file must be inside the repository (it can stay untracked). An optional
   `.agent-sandbox/CLAUDE.md` adds project notes to the briefing Claude gets.
3. **Start it** from the repository:

   ```bash
   agent-sandbox
   ```

   The first run asks you to accept the config, builds the images and installs the project's `mise.toml` tools, which takes a few
   minutes. Then run `claude` in the VM shell and log in once; the login is kept in a volume of its own, separate from your host's.

Next: [usage.md](usage.md).
