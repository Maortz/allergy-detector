# Flutter SDK + Dart + Android SDK + git baked in (cirruslabs images live on GHCR)
FROM ghcr.io/cirruslabs/flutter:stable

# --- Node 20 (for Claude Code CLI) + dev CLI tools ---
RUN curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y --no-install-recommends \
        nodejs \
        gh \
        ripgrep \
        fd-find \
        jq \
        ca-certificates \
        openssh-server \
        tmux \
    # fd ships as `fdfind` on Debian/Ubuntu; expose the usual `fd` name
    && ln -sf "$(command -v fdfind)" /usr/local/bin/fd \
    # yq (mikefarah) — not packaged reliably, grab the static binary
    && curl -fsSL https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64 \
        -o /usr/local/bin/yq \
    && chmod +x /usr/local/bin/yq \
    # gcloud CLI
    && curl -fsSL https://dl.google.com/dl/cloudsdk/channels/rapid/downloads/google-cloud-cli-linux-x86_64.tar.gz \
        | tar -xz -C /opt \
    && /opt/google-cloud-sdk/install.sh --quiet --path-update false \
    && ln -s /opt/google-cloud-sdk/bin/gcloud /usr/local/bin/gcloud \
    && ln -s /opt/google-cloud-sdk/bin/gsutil /usr/local/bin/gsutil \
    && rm -rf /var/lib/apt/lists/*

# --- supercronic (non-root cron for Docker) ---
RUN curl -fsSL https://github.com/aptible/supercronic/releases/latest/download/supercronic-linux-amd64 \
    -o /usr/local/bin/supercronic \
    && chmod +x /usr/local/bin/supercronic

# --- E2E web inside the container (#489): just, socat (forwards 127.0.0.1:<api
# port> to the host's Supabase; scripts/e2e/run.sh --external-backend), and a
# pinned Chrome for Testing + the same-version chromedriver. run.sh finds them
# under /opt/chrome-for-testing/<version>/. Chrome's runtime libs come from the
# archive's own deb.deps via apt-get satisfy (handles noble's t64 renames).
# Both just and Chrome for Testing are pinned; bump the ARGs deliberately.
ARG JUST_VERSION=1.59.0
ARG CFT_VERSION=158.0.8127.107
RUN apt-get update \
    && apt-get install -y --no-install-recommends socat unzip \
    && curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --tag "${JUST_VERSION}" --to /usr/local/bin \
    && just --version \
    && mkdir -p /opt/chrome-for-testing/${CFT_VERSION} \
    && curl -fsSL -o /tmp/chrome-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/${CFT_VERSION}/linux64/chrome-linux64.zip \
    && curl -fsSL -o /tmp/chromedriver-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/${CFT_VERSION}/linux64/chromedriver-linux64.zip \
    && unzip -q /tmp/chrome-linux64.zip -d /opt/chrome-for-testing/${CFT_VERSION} \
    && unzip -q /tmp/chromedriver-linux64.zip -d /opt/chrome-for-testing/${CFT_VERSION} \
    && rm /tmp/chrome-linux64.zip /tmp/chromedriver-linux64.zip \
    && apt-get satisfy -y --no-install-recommends "$(paste -sd, /opt/chrome-for-testing/${CFT_VERSION}/chrome-linux64/deb.deps)" \
    && chmod -R a+rX /opt/chrome-for-testing \
    && /opt/chrome-for-testing/${CFT_VERSION}/chrome-linux64/chrome --version \
    && /opt/chrome-for-testing/${CFT_VERSION}/chromedriver-linux64/chromedriver --version \
    && rm -rf /var/lib/apt/lists/*

# --- Claude Code CLI ---
RUN npm install -g @anthropic-ai/claude-code

# --- non-root user (Claude refuses --dangerously-skip-permissions as root) ---
# base image already occupies UID/GID 1000, so use 1001 to avoid collision
ARG UID=1001
ARG GID=1001
RUN groupadd -g ${GID} dev 2>/dev/null || true \
    && useradd -m -u ${UID} -g ${GID} -s /bin/bash dev \
    && mkdir -p /workspace /home/dev/.pub-cache /home/dev/.claude /home/dev/.gradle /home/dev/.local/bin \
    && chown -R dev:dev /workspace /home/dev \
    # let non-root user use the baked-in Flutter SDK
    && git config --system --add safe.directory /sdks/flutter \
    && git config --system --add safe.directory /workspace \
    && chown -R dev:dev /sdks/flutter

# baked-in seed for Claude settings; entrypoint merges it into the
# (volume-mounted) ~/.claude/settings.json at container start
COPY --chown=dev:dev claude-settings.seed.json /opt/claude/settings.seed.json
COPY --chown=dev:dev orchestrators.crontab /opt/claude/orchestrators.crontab
COPY --chown=dev:dev entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# Pre-install NDK required by Flutter 3.44+ (28.2.13676358) so agents don't hit
# the read-only /opt/android-sdk-linux at build time and OOM trying /tmp fallback.
RUN sdkmanager "ndk;28.2.13676358"

USER dev
WORKDIR /workspace
ENV PATH="/home/dev/.local/bin:/home/dev/.pub-cache/bin:${PATH}"

# --- rtk (Rust Token Killer) — installs to ~/.local/bin ---
RUN curl -fsSL https://raw.githubusercontent.com/rtk-ai/rtk/refs/heads/master/install.sh | sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["bash"]
