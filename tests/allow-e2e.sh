#!/usr/bin/env bash
# End-to-end test of `allow`, `revoke`, `allowed` and `pending` against the real proxy container, started by the launcher's own
# functions on its own networks. A curl container on the internal network stands in for the VM, so no KVM or GitHub App is needed.
# Needs podman, jq and internet access to github.com and proxy.golang.org. E2E_SKIP_BUILD=1 uses an existing agent-sandbox-proxy image.
set -euo pipefail

root="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
launcher="$root/bin/agent-sandbox"
client_image="${E2E_CLIENT_IMAGE:-mirror.gcr.io/curlimages/curl:8.11.1}"
tmp="$(mktemp -d)"
# XDG_DATA_HOME and XDG_RUNTIME_DIR stay as they are: podman keeps its images and state there.
export XDG_STATE_HOME="$tmp/state" AGENT_SANDBOX_DATA_DIR="$tmp/data" AGENT_SANDBOX_RUNTIME_DIR="$tmp/run"
# shellcheck source=/dev/null
source "$launcher"

# One sandbox at a time: these names are shared with a real one.
if podman container exists agent-sandbox-proxy; then
    echo "a sandbox is running (container agent-sandbox-proxy): stop it first" >&2
    exit 1
fi
trap 'stop_stack; rm -rf "$tmp"' EXIT

allowed_url="https://github.com/robots.txt"
extra_host="proxy.golang.org"
extra_url="https://$extra_host/golang.org/x/text/@v/list"
fails=0

ok() { echo "ok   $1"; }
bad() {
    echo "FAIL $1"
    fails=$((fails + 1))
}

# check <name> <command...>: ok if it succeeds. refuse <name> <command...>: ok if it fails.
check() {
    local name="$1"
    shift
    if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi
}
refuse() {
    local name="$1"
    shift
    if "$@" >/dev/null 2>&1; then bad "$name"; else ok "$name"; fi
}
# has <name> <text> <command...>: ok if the output of the command, which may fail, contains the text. lacks is the opposite.
has() {
    local name="$1" want="$2" out
    shift 2
    out="$("$@" 2>&1)" || true
    if [[ "$out" == *"$want"* ]]; then ok "$name"; else bad "$name (wanted '$want', got: $out)"; fi
}
lacks() {
    local name="$1" unwanted="$2" out
    shift 2
    out="$("$@" 2>&1)" || true
    if [[ "$out" != *"$unwanted"* ]]; then ok "$name"; else bad "$name (found '$unwanted' in: $out)"; fi
}

# The launcher in a project, without a terminal: a prompt must not be able to read one.
launch_in() {
    local dir="$1"
    shift
    (cd "$dir" && setsid -w "$launcher" "$@" </dev/null 2>&1)
}
launch() { launch_in "$proj" "$@"; }

# A request from the internal network through the proxy, as the VM makes it.
via_proxy() {
    podman run --rm --network agent-sandbox-internal -v "$AGENT_SANDBOX_CA_DIR/ca.crt:/ca.crt:ro,z" "$client_image" \
        -fsS -m 20 -o /dev/null --proxy http://proxy:8080 --cacert /ca.crt "$1"
}
# The management API is on the proxy's loopback: from the internal network it must not answer.
management_from_vm() {
    podman run --rm --network agent-sandbox-internal "$client_image" -sS -m 5 -X POST --noproxy '*' http://proxy:9092/v1/reload
}

in_run_files() { jq -e --arg h "$1" '.sandbox.network.allowedDomains | index($h)' "$AGENT_SANDBOX_RUN_DIR/managed-settings.json"; }
in_proxy_config() { jq -e --arg h "$1" '.transforms[0].config.domains | index($h)' "$AGENT_SANDBOX_RUN_DIR/iron-proxy.json"; }

# The launcher's start, without the VM: run files, then the proxy.
start_stack() {
    rm -f "$RUNTIME_DOMAINS"
    generate_run_files "$proj/.agent-sandbox"
    stop_stack
    start_proxy
    local _
    for _ in $(seq 1 30); do
        if podman logs agent-sandbox-proxy 2>&1 | grep -q 'tunnel proxy starting'; then return 0; fi
        sleep 1
    done
    podman logs agent-sandbox-proxy >&2
    return 1
}

proj="$tmp/proj"
other="$tmp/other"
mkdir -p "$proj/.agent-sandbox" "$other"
git -C "$proj" init -q
git -C "$other" init -q
printf 'GITHUB_REPOS=e2e\n' >"$proj/.agent-sandbox/config.env"
# shellcheck disable=SC2034 # read by the launcher's generate_run_files
EXTRA_DOMAINS=""
project_paths "$proj"
ensure_ca
mkdir -p "$AGENT_SANDBOX_TOKEN_DIR"
printf 'placeholder' >"$AGENT_SANDBOX_TOKEN_DIR/github-token"
if [[ "${E2E_SKIP_BUILD:-0}" != 1 ]]; then podman build -q -t agent-sandbox-proxy "$root/proxy" >/dev/null; fi
podman pull -q "$client_image" >/dev/null
start_stack

check "a default host is reachable through the proxy" via_proxy "$allowed_url"
has "a host outside the allowlist is refused" "403" via_proxy "$extra_url"
has "pending lists the refused host" "$extra_host" launch pending
lacks "pending shows the host without its port" "$extra_host:443" launch pending
refuse "the management API is not reachable from the VM's network" management_from_vm

has "allow adds the host to the running sandbox" "allowed $extra_host" launch allow "$extra_host"
check "the host is reachable at once, without a restart" via_proxy "$extra_url"
check "the Claude settings list it" in_run_files "$extra_host"
check "the proxy config lists it" in_proxy_config "$extra_host"
has "allowed shows it for this run" "$extra_host" launch allowed
lacks "pending no longer lists it" "$extra_host" launch pending

has "revoke removes it" "revoked $extra_host" launch revoke "$extra_host"
has "the host is refused again" "403" via_proxy "$extra_url"
refuse "the Claude settings no longer list it" in_run_files "$extra_host"
refuse "the proxy config no longer lists it" in_proxy_config "$extra_host"
has "a host from the project config cannot be revoked" "project config" launch revoke github.com

for host in '*' com '*.com' 'a b' 'evil.com:443' 'UPPER.example.com' '*.-x.example.com' 'a..example.com'; do
    has "a bad host is refused: $host" "not a usable host" launch allow --yes "$host"
done
has "a wildcard needs confirmation" "not allowed" launch allow '*.golang.org'
has "a wildcard is accepted with --yes" "allowed *.golang.org" launch allow --yes '*.golang.org'
check "the wildcard reaches the proxy config" in_proxy_config '*.golang.org'
has "and can be revoked" "revoked *.golang.org" launch revoke '*.golang.org'

has "another project cannot change this sandbox" "no sandbox is running for this project" launch_in "$other" allow example.org

launch allow session-only.example.net >/dev/null
has "a saved host is stored outside the repository" "allowed $extra_host" launch allow --save "$extra_host"
check "and reachable at once" via_proxy "$extra_url"
check "the saved file is in the user's data directory" grep -qxF "$extra_host" "$SAVED_DOMAINS"
start_stack
check "a saved host survives a restart" via_proxy "$extra_url"
refuse "a host allowed for one run does not" in_proxy_config session-only.example.net
has "revoke removes a saved host" "revoked $extra_host" launch revoke "$extra_host"
refuse "and it is gone from the saved file" grep -qxF "$extra_host" "$SAVED_DOMAINS"
has "the host is refused again after revoking it" "403" via_proxy "$extra_url"

stop_stack
has "without a sandbox, allow asks for --save" "use --save" launch allow "$extra_host"
has "with --save it applies from the next start" "allowed $extra_host" launch allow --save "$extra_host"

if [[ "$fails" -eq 0 ]]; then echo "all passed"; else
    echo "$fails failed"
    exit 1
fi
