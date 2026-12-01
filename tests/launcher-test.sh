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

# Cluster access (opt-in): omnictl and kubectl are stubs; what matters is what the launcher asks for and when it refuses.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/omnictl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STUB_LOG"
out="${*: -1}"
printf 'apiVersion: v1\nkind: Config\n' >"$out"
STUB
cat >"$tmp/bin/kubectl" <<'STUB'
#!/usr/bin/env bash
case "$*" in
*"auth can-i"*) [[ -n "${STUB_NO_ANSWER:-}" ]] && exit 1; echo "${STUB_CAN:-no}"; [[ "${STUB_CAN:-no}" == yes ]] ;;
*"config view"*) printf 'https://acme.kubernetes.eu.omni.example.io:443' ;;
esac
STUB
chmod +x "$tmp/bin/omnictl" "$tmp/bin/kubectl"
export STUB_LOG="$tmp/omnictl.log"
OLDPATH="$PATH"
PATH="$tmp/bin:$PATH"
cluster_config='GITHUB_APP_SOPS=k8s/app.enc.yaml\nOMNI_CLUSTER=homeserver\n'
config "$cluster_config"
trust
expect "cluster access is minted for a read-only group" "cluster:  homeserver (acme.kubernetes.eu.omni.example.io)"
if grep -q -- '--groups claude-sandbox' "$STUB_LOG" && grep -q -- '--ttl 8h' "$STUB_LOG" && ! grep -q system:masters "$STUB_LOG"; then
    ok "omnictl gets the read-only group and the default ttl, never system:masters"
else bad "omnictl arguments: $(cat "$STUB_LOG")"; fi
if [[ -s "$tmp/run/agent-sandbox-run/$id/kubeconfig" ]]; then ok "kubeconfig is written for the VM"; else bad "kubeconfig missing"; fi
if jq -e '.sandbox.network.allowedDomains | index("acme.kubernetes.eu.omni.example.io")' "$settings" >/dev/null; then
    ok "the Kubernetes API host is allowed automatically"
else bad "kube host not in allowedDomains"; fi
STUB_CAN=yes expect "a token that can do too much is refused" "refusing to start"
if [[ ! -s "$tmp/run/agent-sandbox-run/$id/kubeconfig" ]]; then ok "the refused kubeconfig is deleted"; else bad "refused kubeconfig was kept"; fi
STUB_NO_ANSWER=1 expect "no answer from the API server is refused too (fail closed)" "refusing to start"
config 'GITHUB_APP_SOPS=k8s/app.enc.yaml\nOMNI_CLUSTER=homeserver\nKUBE_GROUP=system:masters\n'
expect "system:masters is rejected as the group" "bad KUBE_GROUP"
config 'GITHUB_APP_SOPS=k8s/app.enc.yaml\nOMNI_CLUSTER=homeserver\nKUBE_TTL=8760h\n'
expect "a long ttl is rejected" "bad KUBE_TTL"
config 'GITHUB_APP_SOPS=k8s/app.enc.yaml\n'
trust
expect "without OMNI_CLUSTER no cluster access is requested" "cluster:  none"
: >"$STUB_LOG"
run_prepare >/dev/null
if [[ ! -s "$STUB_LOG" ]]; then ok "omnictl is not called when disabled"; else bad "omnictl was called"; fi
PATH="$OLDPATH"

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
