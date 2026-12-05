#!/usr/bin/env bash
# Runs inside the builder image. The Ruby core (tmp/wasmify/ruby.wasm) is built once; delete it after changing wasm gems.
set -euo pipefail
bundle install -j8 --quiet
# The wasm Ruby is configured for /usr/local too; with the host headers there, mkmf compiles gems against them.
mv /usr/local/include/ruby-3.3.0 /usr/local/include/ruby-3.3.0.host
[ -f tmp/wasmify/ruby.wasm ] || bin/rails wasmify:build:core
bin/rails wasmify:pack
chown -R "${HOST_UID:-0:0}" build rubies tmp pwa/public
