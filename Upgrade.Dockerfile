# syntax=docker/dockerfile:1
ARG TARGET_IMAGE=agent-sandbox:base
ARG CURRENT_IMAGE=agent-sandbox:dev
FROM ${TARGET_IMAGE} AS target
FROM ${CURRENT_IMAGE}
USER root
ARG SANDBOX_HOME=/home/sandbox
COPY --from=target /usr/local/go /opt/agent-sandbox-upgrade/go
COPY --from=target /usr/local/lib/node_modules/npm /opt/agent-sandbox-upgrade/npm
COPY --from=target /usr/local/bin/node /usr/local/bin/node
COPY --from=target /usr/local/bin/agent-entrypoint /usr/local/bin/agent-entrypoint
COPY --from=target /usr/local/bin/agy /usr/local/bin/agy
COPY --from=target /etc/apt/sources.list.d/debian.sources /opt/agent-sandbox-upgrade/debian.sources
COPY --from=target /usr/share/keyrings /opt/agent-sandbox-upgrade/keyrings
COPY upgrade-image.sh /opt/agent-sandbox-upgrade/upgrade-image.sh
RUN bash /opt/agent-sandbox-upgrade/upgrade-image.sh \
    && mkdir -p "$(dirname "$SANDBOX_HOME")" \
    && if [ "$(getent passwd node | cut -d: -f6)" != "$SANDBOX_HOME" ]; then \
         usermod --home "$SANDBOX_HOME" --move-home node; \
       fi
ENV HOME=${SANDBOX_HOME} CODEX_HOME=${SANDBOX_HOME}/.codex PATH="/usr/local/go/bin:${SANDBOX_HOME}/go/bin:${SANDBOX_HOME}/.local/bin:${PATH}" \
    DISABLE_AUTOUPDATER=1 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
USER node
WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/agent-entrypoint"]
CMD ["shell"]
