#!/usr/bin/env bash
# Tests of bin/agent-sandbox that need no podman, KVM or secrets: config parsing, the trust check and file generation.
# Uses `agent-sandbox prepare` in a throwaway git repository.
set -euo pipefail

root="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
launcher="$root/bin/agent-sandbox"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data" XDG_RUNTIME_DIR="$tmp/run"
proj="$tmp/proj"
mkdir -p "$proj/.agent-sandbox" "$proj/k8s" "$tmp/state"
git -C "$proj" init -q
touch "$proj/k8s/app.enc.yaml"
fails=0

ok() { echo "ok   $1"; }
bad() {
    echo "FAIL $1"
    fails=$((fails + 1))
}
# run <name> <expected exit: 0|1> <stderr/stdout must contain> [env...]
run_prepare() { (cd "${PROJECT:-$proj}" && "$launcher" prepare </dev/null 2>&1) || true; }
expect() {
    local name="$1" needle="$2" out
    out="$(run_prepare)"
    if [[ "$out" == *"$needle"* ]]; then ok "$name"; else
        bad "$name (wanted '$needle', got: $out)"
    fi
}
trust() {
    local id
    id="$(printf '%s' "$proj" | sha256sum | cut -c1-8)"
    mkdir -p "$tmp/state/agent-sandbox/trust"
    cat "$proj/.agent-sandbox/config.env" "$proj/.agent-sandbox/CLAUDE.md" 2>/dev/null | sha256sum | cut -d' ' -f1 \
        >"$tmp/state/agent-sandbox/trust/$id"
}
config() { printf '%b' "$1" >"$proj/.agent-sandbox/config.env"; }

echo 'Validate with kustomize.' >"$proj/.agent-sandbox/CLAUDE.md"
config 'GITHUB_APP_SOPS=k8s/app.enc.yaml\nGITHUB_REPOS=talos-gitops\nEXTRA_DOMAINS="*.example.com www.talos.dev"\n'

expect "untrusted config is refused" "not trusted"
trust
expect "trusted config is accepted" "repos:    talos-gitops"

id="$(printf '%s' "$proj" | sha256sum | cut -c1-8)"
settings="$tmp/run/agent-sandbox-run/$id/managed-settings.json"
if jq -e '.sandbox.network.allowedDomains | index("*.example.com") and index("www.talos.dev") and index("github.com")' "$settings" >/dev/null; then
    ok "wildcards survive and defaults are kept in the generated settings"
else bad "generated allowedDomains"; fi
if grep -q 'Validate with kustomize' "$tmp/run/agent-sandbox-run/$id/CLAUDE.md" && grep -q 'This sandbox' "$tmp/run/agent-sandbox-run/$id/CLAUDE.md"; then
    ok "briefing is the default plus the project notes"
else bad "generated briefing"; fi

proxy_cfg="$tmp/run/agent-sandbox-run/$id/iron-proxy.yaml"
if grep -q '^  - name: allowlist' "$proxy_cfg" && grep -q '^        - "\*\.example\.com"' "$proxy_cfg" &&
    grep -q '^        - "github\.com"' "$proxy_cfg" &&
    awk '/name: allowlist/ {a=NR} /name: secrets/ {s=NR} END {exit !(a && s && a < s)}' "$proxy_cfg"; then
    ok "the proxy config gets the allowlist (defaults and project domains) before the secrets transform"
else bad "generated proxy allowlist"; fi

sed -i 's|EXTRA_DOMAINS="|EXTRA_DOMAINS="evil.com |' "$proj/.agent-sandbox/config.env"
expect "a changed config must be trusted again" "not trusted"

# shellcheck disable=SC2016 # the command substitution is the payload, it must stay unexpanded
config 'GITHUB_APP_SOPS=k8s/app.enc.yaml\nEXTRA_DOMAINS="$(touch %s/pwned)"\n'
sed -i "s|%s|$tmp|" "$proj/.agent-sandbox/config.env"
expect "command substitution is rejected" "bad EXTRA_DOMAINS"
if [[ ! -e "$tmp/pwned" ]]; then ok "nothing was executed"; else bad "config was executed"; fi
config 'GITHUB_APP_SOPS=../../etc/passwd\n'
expect "path traversal is rejected" "bad GITHUB_APP_SOPS"
config 'FOO=bar\n'
expect "unknown keys are rejected" "unknown key FOO"
config 'GITHUB_REPOS=a\n'
expect "GITHUB_APP_SOPS is required" "needs GITHUB_APP_SOPS"
ln -sf /etc/hostname "$proj/k8s/link.yaml"
config 'GITHUB_APP_SOPS=k8s/link.yaml\n'
trust
expect "a symlink out of the repo is rejected" "outside the repository"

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
