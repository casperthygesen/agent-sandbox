#!/usr/bin/env bash
# Tests the optional kubeconfig of image/entrypoint.sh, run as an unprivileged user.
set -euo pipefail

if [[ "$(id -u)" == "0" ]]; then
    echo "run as an unprivileged user: the entrypoint switches users when it runs as root"
    exit 1
fi

root="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
entrypoint="$root/image/entrypoint.sh"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/files" "$tmp/work"
export AGENT_SANDBOX_FILES="$tmp/files"
unset KUBECONFIG
fails=0

# The last line the entrypoint's command printed.
run() {
    local out
    out="$(cd "$tmp/work" && "$entrypoint" "$@" 2>/dev/null)"
    printf '%s' "${out##*$'\n'}"
}

if [[ "$(run bash -c 'echo "${KUBECONFIG:-unset}"')" == unset ]]; then
    echo "ok   without a kubeconfig, KUBECONFIG stays unset"
else
    echo "FAIL KUBECONFIG was set without a file"
    fails=$((fails + 1))
fi

touch "$tmp/files/kubeconfig"
if [[ "$(run bash -c 'echo "$KUBECONFIG"')" == "$tmp/files/kubeconfig" ]]; then
    echo "ok   a kubeconfig sets KUBECONFIG"
else
    echo "FAIL KUBECONFIG is not set from the file"
    fails=$((fails + 1))
fi

if ((fails == 0)); then
    echo "all passed"
else
    echo "$fails failed"
    exit 1
fi
