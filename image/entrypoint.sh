#!/usr/bin/env bash
# Runs as root in the microVM (krun ignores the image USER), trusts the proxy's CA, installs the project tools, drops to appuser.
set -euo pipefail

if [[ "$(id -u)" == "0" ]]; then
    chown appuser: /mise /home/appuser/.claude 2>/dev/null || true
    update-ca-trust 2>/dev/null || echo "warning: update-ca-trust failed" >&2
    exec runuser -u appuser -- "$0" "$@"
fi

echo "Sandbox: $(id -un) in $(pwd), kernel $(uname -r)"
# Built here, as appuser, so it works whether or not the root step above did. git ignores SSL_CERT_FILE.
if cat /etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem /etc/pki/ca-trust/source/anchors/iron-proxy.crt >/tmp/ca-bundle.pem 2>/dev/null; then
    export SSL_CERT_FILE=/tmp/ca-bundle.pem
    export GIT_SSL_CAINFO=/tmp/ca-bundle.pem
else
    echo "warning: the proxy CA is not mounted at /etc/pki/ca-trust/source/anchors/iron-proxy.crt; HTTPS will not verify" >&2
fi

# Optional per-project files from the host (README): kubeconfig, git-identity, signing-key.
files="${AGENT_SANDBOX_FILES:-/etc/agent-sandbox}"
if [[ -f "$files/kubeconfig" ]]; then
    export KUBECONFIG="$files/kubeconfig"
fi
if [[ -f "$files/git-identity" ]]; then
    identity="$(<"$files/git-identity")"
    if [[ "$identity" == *" <"*">" ]]; then
        name="${identity% <*}"
        email="${identity#*<}"
        email="${email%>}"
        export GIT_AUTHOR_NAME="$name" GIT_COMMITTER_NAME="$name" GIT_AUTHOR_EMAIL="$email" GIT_COMMITTER_EMAIL="$email"
    else
        echo "warning: $files/git-identity must read: Name <email>" >&2
    fi
fi
if [[ -f "$files/signing-key" ]]; then
    # a copy, because ssh-keygen rejects a private key that others can read
    install -m 0600 "$files/signing-key" /tmp/signing-key
    git config --global gpg.format ssh
    git config --global user.signingkey /tmp/signing-key
    git config --global commit.gpgsign true
fi

if [[ -f mise.toml ]]; then
    mise trust --quiet mise.toml
    # No time limit: the first run takes minutes, later runs use the cached volume, and an interrupted install resumes.
    echo "Installing the project tools with mise (first run: a few minutes)..."
    mise install || echo "warning: mise install failed; continuing without all project tools (run 'mise install' to retry)" >&2
fi
exec "$@"
