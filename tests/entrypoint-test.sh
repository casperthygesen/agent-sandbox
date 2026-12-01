#!/usr/bin/env bash
# Tests the optional files of image/entrypoint.sh (kubeconfig, git-identity, signing-key), run as an unprivileged user.
set -euo pipefail

if [[ "$(id -u)" == "0" ]]; then
    echo "run as an unprivileged user: the entrypoint switches users when it runs as root"
    exit 1
fi

root="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
entrypoint="$root/image/entrypoint.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp" /tmp/signing-key' EXIT
files="$tmp/files"
mkdir -p "$files" "$tmp/home" "$tmp/work"
export HOME="$tmp/home" AGENT_SANDBOX_FILES="$files" GIT_CONFIG_NOSYSTEM=1
unset KUBECONFIG GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
ssh-keygen -q -t ed25519 -N '' -f "$tmp/key" -C test
fails=0

ok() { echo "ok   $1"; }
bad() {
    echo "FAIL $1"
    fails=$((fails + 1))
}

# Everything the entrypoint and the command print, stdout and stderr.
run() { (cd "$tmp/work" && "$entrypoint" "$@" 2>&1); }
last_line() { printf '%s' "${1##*$'\n'}"; }

out="$(run bash -c 'echo "kubeconfig=${KUBECONFIG:-unset} author=${GIT_AUTHOR_NAME:-unset}"')"
if [[ "$(last_line "$out")" == "kubeconfig=unset author=unset" ]]; then ok "without files nothing is set"; else bad "without files: $out"; fi

touch "$files/kubeconfig"
out="$(run bash -c 'echo "$KUBECONFIG"')"
if [[ "$(last_line "$out")" == "$files/kubeconfig" ]]; then ok "a kubeconfig sets KUBECONFIG"; else bad "kubeconfig: $out"; fi

printf 'Claude Bot <bot@example.com>\n' >"$files/git-identity"
out="$(run bash -c 'echo "$GIT_AUTHOR_NAME|$GIT_AUTHOR_EMAIL|$GIT_COMMITTER_NAME|$GIT_COMMITTER_EMAIL"')"
if [[ "$(last_line "$out")" == "Claude Bot|bot@example.com|Claude Bot|bot@example.com" ]]; then
    ok "git-identity sets author and committer"
else bad "git-identity: $out"; fi

printf 'not an identity\n' >"$files/git-identity"
out="$(run bash -c 'echo "author=${GIT_AUTHOR_NAME:-unset}"')"
if [[ "$out" == *"must read: Name <email>"* && "$(last_line "$out")" == "author=unset" ]]; then
    ok "a malformed git-identity is reported and ignored"
else bad "malformed identity: $out"; fi
rm "$files/git-identity"

cp "$tmp/key" "$files/signing-key"
chmod 0644 "$files/signing-key"
out="$(run bash -c 'git init -q . && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m signed && git cat-file commit HEAD')"
if [[ "$out" == *"gpgsig"* ]]; then ok "a signing-key signs commits, even if the mounted file is world-readable"; else bad "signing: $out"; fi

if ((fails == 0)); then
    echo "all passed"
else
    echo "$fails failed"
    exit 1
fi
