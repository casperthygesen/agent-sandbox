# Claude Code in a libkrun microVM. Project tools come from the project's mise.toml at first start; the managed settings and
# the briefing are mounted at run time.
FROM quay.io/fedora/fedora:46

ARG HOST_UID=1000
ARG HOST_GID=1000

# hadolint ignore=DL3041
RUN dnf install -y --setopt=install_weak_deps=False \
      bash git-core gh jq make ripgrep curl tar gzip unzip which procps-ng ncurses tmux openssh-clients util-linux shadow-utils \
      python3 python3-pip pipx nodejs bubblewrap socat \
 && dnf clean all

# krun ignores USER and boots as root; the entrypoint switches to this user.
RUN groupadd -g "${HOST_GID}" appuser \
 && useradd -l -u "${HOST_UID}" -g "${HOST_GID}" -m appuser \
 && mkdir -p /mise /home/appuser/.claude \
 && chown appuser:appuser /mise /home/appuser/.claude

USER appuser
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# `agent-sandbox update` changes this, which redoes the install below and keeps the layers above cached.
ARG REFRESH=0
RUN curl -fsSL https://mise.run | sh \
 && curl -fsSL https://claude.ai/install.sh | bash
# hadolint ignore=DL3002
USER root

COPY entrypoint.sh /entrypoint.sh
COPY push-signed /usr/local/bin/push-signed
RUN chmod 0755 /entrypoint.sh /usr/local/bin/push-signed

ENV PATH="/home/appuser/.local/bin:/mise/shims:${PATH}" \
    MISE_DATA_DIR=/mise \
    CLAUDE_CONFIG_DIR=/home/appuser/.claude \
    TERM=xterm-256color \
    COLORTERM=truecolor
WORKDIR /app
ENTRYPOINT ["/entrypoint.sh"]
CMD ["/bin/bash"]
