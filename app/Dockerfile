# Official OpenClaw image plus EXTRA_APT_PACKAGES, built on the server.
# Keep the base's ENTRYPOINT/CMD: tini starts docker-entrypoint.mjs, which runs the gateway as `node`.
ARG OPENCLAW_IMAGE_TAG=2026.9.3
FROM ghcr.io/openclaw/openclaw:${OPENCLAW_IMAGE_TAG}

ARG EXTRA_APT_PACKAGES="git jq curl unzip"
USER root
RUN if [ -n "${EXTRA_APT_PACKAGES}" ]; then \
      apt-get -o Acquire::Retries=3 update \
      && apt-get -o Acquire::Retries=3 install -y --no-install-recommends ${EXTRA_APT_PACKAGES} \
      && rm -rf /var/lib/apt/lists/*; \
    fi
USER node

LABEL org.opencontainers.image.title="openclaw-agent" \
      org.opencontainers.image.description="OpenClaw on AWS Lightsail" \
      org.opencontainers.image.base.name="ghcr.io/openclaw/openclaw"
