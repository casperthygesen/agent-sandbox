# Setup

Once per machine, then once per project.

## On the machine

You need:

- hardware with KVM (`ls /dev/kvm`);
- rootless podman with the netavark network backend (`podman info --format '{{.Host.NetworkBackend}}'` prints `netavark`);
- **krun**: podman's runtime (crun) built with libkrun support, and libkrun 1.8 or newer.
  `agent-sandbox` checks the last point itself; by hand, `crun --version | grep LIBKRUN` must match and `ldconfig -p | grep libkrun.so`
  must list the library.

The other tools are `jq`, `git`, `curl`, `openssl` and, for the workflow in [usage.md](usage.md), `tmux`.

### Fedora

```bash
sudo dnf install podman crun-krun jq git curl openssl tmux
```

Fedora's crun is built with libkrun, and `crun-krun` installs the library.

### Debian and Ubuntu

The ordinary tools install with `sudo apt install podman jq git curl openssl tmux`, but no release ships krun, so the sandbox does not
start until you provide it:

- Debian's `crun` is built without libkrun support in every release (checked in the 1.31 packaging in unstable and testing).
- `libkrun` (1.19.4) is only in unstable, and `libkrunfw` only in testing and unstable.
- Ubuntu's archive was not checked; it takes most packages from Debian, so expect the same.

What remains is to build crun with libkrun yourself (`./configure --with-libkrun`, which needs the libkrun headers) against libkrun and
libkrunfw from unstable or built from source. That route has not been tried here. `agent-sandbox build` runs the krun check, so you
can see when you have it.

### Install the tool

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
