#!/usr/bin/env bash
# Tests libexec/github-token with plain credential files and a stub curl: the request it makes and the JWT it signs.
set -euo pipefail

root="$(dirname "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/app"
fails=0

ok() { echo "ok   $1"; }
bad() {
    echo "FAIL $1"
    fails=$((fails + 1))
}

# A curl that records its arguments, one per line, and answers like GitHub's token endpoint.
cat >"$tmp/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$CURL_LOG"
printf '{"token":"ghs_fake"}'
STUB
chmod +x "$tmp/bin/curl"

openssl genrsa -out "$tmp/key.pem" 2048 2>/dev/null
openssl rsa -in "$tmp/key.pem" -pubout -out "$tmp/pub.pem" 2>/dev/null
printf '123456\n' >"$tmp/app/app-id"
printf '7654321\n' >"$tmp/app/installation-id"
cp "$tmp/key.pem" "$tmp/app/private-key.pem"

export CURL_LOG="$tmp/curl.log"
PATH="$tmp/bin:$PATH" "$root/libexec/github-token" "$tmp/out/token" "$tmp/app" "my-repo,other" once

if [[ "$(<"$tmp/out/token")" == ghs_fake ]]; then ok "the token is written to the output file"; else bad "token file"; fi

args="$(<"$CURL_LOG")"
if [[ "$args" == *"/app/installations/7654321/access_tokens"* ]]; then ok "it asks for the installation's token"; else bad "request URL"; fi

# the JWT, from the Authorization header
jwt=""
while IFS= read -r line; do
    if [[ "$line" == "Authorization: Bearer "* ]]; then jwt="${line#Authorization: Bearer }"; fi
done <"$CURL_LOG"
IFS=. read -r header payload signature <<<"$jwt"

# base64url to bytes: restore the alphabet and the padding
unb64() {
    local s="$1"
    while ((${#s} % 4)); do s+="="; done
    printf '%s' "$s" | tr '_-' '/+' | base64 -d
}
if [[ "$(unb64 "$payload" | jq -r .iss)" == 123456 ]]; then ok "the JWT names the App"; else bad "JWT issuer"; fi
unb64 "$signature" >"$tmp/sig.bin"
if printf '%s' "$header.$payload" | openssl dgst -sha256 -verify "$tmp/pub.pem" -signature "$tmp/sig.bin" >/dev/null; then
    ok "the JWT is signed with the App's private key"
else bad "JWT signature"; fi

if [[ "$args" == *'"repositories":["my-repo","other"]'* ]]; then ok "the token is limited to the given repositories"; else bad "repositories: $args"; fi

if ((fails == 0)); then
    echo "all passed"
else
    echo "$fails failed"
    exit 1
fi
