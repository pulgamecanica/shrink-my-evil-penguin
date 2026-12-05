FROM ruby:3.3.14-slim-trixie
RUN apt-get update -qq && apt-get install -y -qq build-essential git libyaml-dev pkg-config curl xz-utils unzip && rm -rf /var/lib/apt/lists
ARG WASI_VFS=0.6.2
RUN curl -fsSL -o /tmp/wasi-vfs.zip https://github.com/kateinoigakukun/wasi-vfs/releases/download/v$WASI_VFS/wasi-vfs-cli-x86_64-unknown-linux-gnu.zip && \
    unzip -q /tmp/wasi-vfs.zip -d /usr/local/bin && rm /tmp/wasi-vfs.zip && wasi-vfs --version
