FROM debian:trixie-slim

LABEL org.opencontainers.image.title="Minimal Samba Server"

LABEL org.opencontainers.image.description="A lightweight and secure Samba server for Docker with automatic user provisioning through environment variables."

LABEL org.opencontainers.image.source="https://github.com/ferreira-igor/minimal-samba-server"

LABEL org.opencontainers.image.licenses="GPL-3.0"

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        samba \
        samba-common-bin \
        tini \
        acl && \
    rm -rf /var/lib/apt/lists/*

RUN mkdir -p /var/log/samba

COPY smb.conf /etc/samba/smb.conf.template
COPY entrypoint.sh /entrypoint.sh

RUN chmod +x /entrypoint.sh

EXPOSE 445/tcp

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD bash -c 'exec 3<>/dev/tcp/127.0.0.1/445'

ENTRYPOINT ["/usr/bin/tini", "--", "/entrypoint.sh"]
