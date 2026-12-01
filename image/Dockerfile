# Agent sandbox image: Claude Code in a libkrun microVM (podman --runtime=krun), see the repo README.
# Project CLI tools are not baked in: the entrypoint runs `mise install` against the project's mise.toml into a cached
# volume. The managed settings and the briefing are mounted at run time (see bin/agent-sandbox), not baked in.
FROM quay.io/fedora/fedora:45

ARG HOST_UID=1000
ARG HOST_GID=1000

# Pinning dnf package versions would break on every Fedora update; the base image tag is the pin.
# hadolint ignore=DL3041
RUN dnf install -y --setopt=install_weak_deps=False \
      bash git-core gh jq make ripgrep curl tar gzip unzip which procps-ng tmux openssh-clients util-linux shadow-utils \
      python3 python3-pip pipx nodejs bubblewrap socat \
 && dnf clean all

# microVMs always boot as root and ignore USER, so the unprivileged user is created here and entered by the entrypoint.
RUN groupadd -g "${HOST_GID}" appuser \
 && useradd -l -u "${HOST_UID}" -g "${HOST_GID}" -m appuser \
 && mkdir -p /mise /home/appuser/.claude \
 && chown appuser:appuser /mise /home/appuser/.claude

USER appuser
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
RUN curl -fsSL https://mise.run | sh \
 && curl -fsSL https://claude.ai/install.sh | bash
# hadolint ignore=DL3002
USER root

COPY entrypoint.sh /entrypoint.sh
RUN chmod 0755 /entrypoint.sh

# SSL_CERT_FILE: the system bundle, which update-ca-trust extends with the proxy's CA at start. Tools that look for the store at
# Debian paths (mise's rustls build) otherwise fall back to bundled roots and reject the proxy's certificates.
ENV PATH="/home/appuser/.local/bin:/mise/shims:${PATH}" \
    MISE_DATA_DIR=/mise \
    SSL_CERT_FILE=/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem \
    CLAUDE_CONFIG_DIR=/home/appuser/.claude \
    TERM=xterm-256color \
    COLORTERM=truecolor
WORKDIR /app
ENTRYPOINT ["/entrypoint.sh"]
CMD ["/bin/bash"]
