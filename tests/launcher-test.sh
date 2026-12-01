#!/usr/bin/env bash
# shellcheck disable=SC2016 # the test hooks are written from single-quoted source on purpose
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
    for f in config.env CLAUDE.md prepare; do if [[ -f "$proj/.agent-sandbox/$f" ]]; then cat "$proj/.agent-sandbox/$f"; fi; done | sha256sum | cut -d' ' -f1 \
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

# The project hook (.agent-sandbox/prepare): runs on the host after trust, may add files, domains and VM env, fail-closed.
config 'GITHUB_APP_SOPS=k8s/app.enc.yaml\n'
hook="$proj/.agent-sandbox/prepare"
run_dir="$tmp/run/agent-sandbox-run/$id"
cat >"$hook" <<'HOOK'
#!/usr/bin/env bash
echo "secret-file" >"$AGENT_SANDBOX_FILES/cred"
echo "api.example.org" >>"$AGENT_SANDBOX_RUN_DIR/extra-domains"
echo "MY_SETTING=/etc/agent-sandbox/cred" >>"$AGENT_SANDBOX_RUN_DIR/vm.env"
echo "ran in $PWD with project $AGENT_SANDBOX_PROJECT" >"$AGENT_SANDBOX_RUN_DIR/hook.ran"
HOOK
expect "a hook that changed the trusted files must be trusted again" "not trusted"
trust
expect "a trusted hook runs" "hook:     $hook"
if [[ "$(cat "$run_dir/vm-files/cred")" == secret-file && "$(cat "$run_dir/vm.env")" == "MY_SETTING=/etc/agent-sandbox/cred" ]]; then
    ok "the hook's files and environment are collected"
else bad "hook output not collected"; fi
if jq -e '.sandbox.network.allowedDomains | index("api.example.org")' "$run_dir/managed-settings.json" >/dev/null; then
    ok "the hook's domains reach the generated settings"
else bad "hook domain missing"; fi
if grep -q "ran in $proj with project $proj" "$run_dir/hook.ran"; then ok "the hook runs in the project directory"; else bad "hook cwd/env"; fi

printf '#!/usr/bin/env bash\nexit 3\n' >"$hook"
trust
expect "a failing hook stops the launch" "prepare failed"
printf '#!/usr/bin/env bash\necho "evil.com/x" >>"$AGENT_SANDBOX_RUN_DIR/extra-domains"\n' >"$hook"
trust
expect "a bad domain from the hook is rejected" "bad domain"
printf '#!/usr/bin/env bash\necho "HTTPS_PROXY=http://evil:1" >>"$AGENT_SANDBOX_RUN_DIR/vm.env"\n' >"$hook"
trust
expect "the hook may not override the proxy settings" "may not set HTTPS_PROXY"
printf '#!/usr/bin/env bash\necho "GIT_SSH_COMMAND=x" >>"$AGENT_SANDBOX_RUN_DIR/vm.env"\n' >"$hook"
trust
expect "the hook may not set GIT_*" "may not set GIT_SSH_COMMAND"
printf '#!/usr/bin/env bash\necho "X=a b;rm" >>"$AGENT_SANDBOX_RUN_DIR/vm.env"\n' >"$hook"
trust
expect "unsafe values in vm.env are rejected" "bad vm.env line"
rm -f "$hook"
trust
expect "without a hook nothing extra is added" "run dir:"
if [[ ! -s "$run_dir/vm.env" && -z "$(ls -A "$run_dir/vm-files")" ]]; then ok "and the files and env are empty"; else bad "stale hook output"; fi

mv "$proj/.agent-sandbox/CLAUDE.md" "$tmp/CLAUDE.md.bak"
trust
expect "a project with only config.env works (optional files may be missing)" "repos:"
mv "$tmp/CLAUDE.md.bak" "$proj/.agent-sandbox/CLAUDE.md"
trust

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
