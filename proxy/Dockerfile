# iron-proxy: the sandbox's only way out. No public image exists, so the checksum-verified release binary is installed here.
# The config is generated per run and mounted.
FROM mirror.gcr.io/library/alpine:3.24
# renovate: datasource=github-releases depName=paradigmxyz/iron-proxy
ARG IRON_PROXY_VERSION=0.61.0
SHELL ["/bin/ash", "-o", "pipefail", "-c"]
RUN apk add --no-cache curl ca-certificates \
 && base="https://github.com/paradigmxyz/iron-proxy/releases/download/v${IRON_PROXY_VERSION}" \
 && tarball="iron-proxy_${IRON_PROXY_VERSION}_linux_amd64.tar.gz" \
 && cd /tmp \
 && curl -fsSL "${base}/${tarball}" -o "${tarball}" \
 && curl -fsSL "${base}/checksums.txt" | grep -F "  ${tarball}" | sha256sum -c - \
 && tar -xzf "${tarball}" iron-proxy \
 && install -m 0755 iron-proxy /usr/local/bin/iron-proxy \
 && rm -f "${tarball}" iron-proxy
USER 65534:65534
ENTRYPOINT ["/usr/local/bin/iron-proxy"]
CMD ["-config", "/etc/iron-proxy/config.json"]
