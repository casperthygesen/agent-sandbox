#!/usr/bin/env bash
# Runs as root inside the microVM (krun ignores the image USER), installs the project tools and drops to appuser.
set -euo pipefail

if [[ "$(id -u)" == "0" ]]; then
    # Volumes may come up root-owned; the user's HOME and tool cache must be writable for appuser.
    chown appuser: /mise /home/appuser/.claude 2>/dev/null || true
    # the proxy CA is mounted into the anchors directory by compose; make the system store (curl, git, gh) trust it
    update-ca-trust 2>/dev/null || echo "warning: update-ca-trust failed, HTTPS to GitHub may not verify" >&2
    exec runuser -u appuser -- "$0" "$@"
fi

echo "Sandbox: $(id -un) in $(pwd), kernel $(uname -r)"
if [[ -f mise.toml ]]; then
    mise trust --quiet mise.toml
    mise install --quiet || echo "warning: mise install failed (network allowlist?), continuing without project tools" >&2
fi
exec "$@"
