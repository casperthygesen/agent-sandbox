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
# Trust the proxy CA for tools that honour SSL_CERT_FILE (mise, Go, curl) without relying on the root-only update-ca-trust above.
if cat /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem /etc/pki/ca-trust/source/anchors/iron-proxy.crt >/tmp/ca-bundle.pem 2>/dev/null; then
    export SSL_CERT_FILE=/tmp/ca-bundle.pem
else
    echo "warning: the proxy CA is not mounted at /etc/pki/ca-trust/source/anchors/iron-proxy.crt; HTTPS through the proxy will not verify" >&2
fi
if [[ -f mise.toml ]]; then
    mise trust --quiet mise.toml
    # Bounded, so a stuck download gives you a shell to debug in. The first run downloads every tool (minutes); they are cached in
    # a volume, so later runs are instant, and an interrupted install resumes where it stopped. Progress is shown, not hidden.
    echo "Installing the project tools with mise (first run: a few minutes, up to 10)..."
    timeout 600 mise install || echo "warning: mise install failed or timed out; continuing without all project tools (run 'mise install' to resume)" >&2
fi
exec "$@"
