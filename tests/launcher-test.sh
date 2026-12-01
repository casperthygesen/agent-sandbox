#!/usr/bin/env bash
# Tests bin/agent-sandbox through `prepare` in a throwaway git repository: no podman, KVM or secrets needed.
set -euo pipefail

root="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
launcher="$root/bin/agent-sandbox"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data" XDG_RUNTIME_DIR="$tmp/run"
proj="$tmp/proj"
mkdir -p "$proj/.agent-sandbox" "$proj/secrets"
git -C "$proj" init -q
touch "$proj/secrets/app.enc.yaml"
fails=0

ok() { echo "ok   $1"; }
bad() {
    echo "FAIL $1"
    fails=$((fails + 1))
}

# Output of `prepare` in $PROJECT (default: the test project).
prepare() { (cd "${PROJECT:-$proj}" && "$launcher" prepare </dev/null 2>&1) || true; }

# expect <name> <text the output must contain>
expect() {
    local out
    out="$(prepare)"
    if [[ "$out" == *"$2"* ]]; then ok "$1"; else bad "$1 (wanted '$2', got: $out)"; fi
}

# check <name> <command...>: ok if the command succeeds
check() {
    local name="$1"
    shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}

# The id and digest below repeat the launcher's, to record a config as accepted without the prompt.
hash_of() {
    local out
    out="$(sha256sum)"
    printf '%s' "${out%% *}"
}
project_id="$(printf '%s' "$proj" | hash_of)"
project_id="${project_id:0:8}"
run="$tmp/run/agent-sandbox-run/$project_id"
trust() {
    mkdir -p "$tmp/state/agent-sandbox/trust"
    for f in config.env CLAUDE.md; do
        if [[ -f "$proj/.agent-sandbox/$f" ]]; then cat "$proj/.agent-sandbox/$f"; fi
    done | hash_of >"$tmp/state/agent-sandbox/trust/$project_id"
}
config() { printf '%b' "$1" >"$proj/.agent-sandbox/config.env"; }

echo 'Validate with the linters.' >"$proj/.agent-sandbox/CLAUDE.md"
config 'GITHUB_APP_SOPS=secrets/app.enc.yaml\nGITHUB_REPOS=my-repo\nEXTRA_DOMAINS="*.example.com docs.example.org"\n'

expect "an unaccepted config is refused" "not trusted"
trust
expect "an accepted config is used" "repos:    my-repo"
expect "the per-project files directory is named after the repository" "files:    $tmp/data/agent-sandbox/files/proj"
check "and it is private to the user" test "$(stat -c %a "$tmp/data/agent-sandbox/files/proj")" = 700

check "the settings get the default and the project domains, wildcards intact" \
    jq -e '.sandbox.network.allowedDomains | index("github.com") and index("*.example.com") and index("docs.example.org")' \
    "$run/managed-settings.json"
check "the proxy allowlist is those same domains, ahead of the secrets transform" \
    jq -e '(.transforms | map(.name)) == ["allowlist", "secrets"] and (.transforms[0].config.domains | index("github.com") and index("*.example.com"))' \
    "$run/iron-proxy.json"
briefing="$(<"$run/CLAUDE.md")"
if [[ "$briefing" == *"This sandbox"* && "$briefing" == *"Validate with the linters."* ]]; then
    ok "the briefing is the default plus the project notes"
else bad "the briefing"; fi

config 'GITHUB_APP_SOPS=secrets/app.enc.yaml\nEXTRA_DOMAINS="*.example.com evil.com"\n'
expect "a changed config must be accepted again" "not trusted"

config "GITHUB_APP_SOPS=secrets/app.enc.yaml\nEXTRA_DOMAINS=\"\$(touch $tmp/pwned)\"\n"
expect "command substitution is rejected" "bad EXTRA_DOMAINS"
if [[ ! -e "$tmp/pwned" ]]; then ok "and nothing was executed"; else bad "the config was executed"; fi
config 'GITHUB_APP_SOPS=../../etc/passwd\n'
expect "path traversal is rejected" "bad GITHUB_APP_SOPS"
config 'FOO=bar\n'
expect "unknown keys are rejected" "unknown key FOO"
config 'GITHUB_REPOS=a\n'
expect "credentials are required" "no GitHub App credentials"
apps="$tmp/data/agent-sandbox/github-app/proj"
mkdir -p "$apps"
printf 123456 >"$apps/app-id"
expect "a credentials directory missing a file is rejected" "missing $apps/installation-id"
printf 7654321 >"$apps/installation-id"
printf key >"$apps/private-key.pem"
trust
expect "plain credential files are used when no sops file is set" "app:      $apps"
config 'GITHUB_APP_SOPS=secrets/app.enc.yaml\n'
trust
expect "a sops file named in config.env takes precedence" "app:      $proj/secrets/app.enc.yaml"
ln -s /etc/hostname "$proj/secrets/link.yaml"
config 'GITHUB_APP_SOPS=secrets/link.yaml\n'
trust
expect "a symlink out of the repository is rejected" "outside the repository"

git -C "$proj" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$proj" worktree add -q "$tmp/wt" -b t
mkdir -p "$tmp/wt/.agent-sandbox"
PROJECT="$tmp/wt" expect "a git worktree is refused" "not a directory"

if ((fails == 0)); then
    echo "all passed"
else
    echo "$fails failed"
    exit 1
fi
