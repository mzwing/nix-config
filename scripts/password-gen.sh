#!/usr/bin/env bash
set -euo pipefail

subcommand="${1:-}"
args="${*:2}"

usage() {
  printf '%s\n' \
    'Usage:' \
    '  just password-gen shadowsocks 128' \
    '  just password-gen shadowsocks 256' \
    '  just password-gen shadowsocks chacha20' \
    '  just password-gen hysteria2' \
    '  just password-gen trojan' \
    '  just password-gen uuid' \
    '  just password-gen reality keypair' \
    '  just password-gen reality shortid' \
    '  just password-gen naive'
}

case "${subcommand}${args:+ $args}" in
  'shadowsocks 128') sing-box generate rand --base64 16 ;;
  'shadowsocks 256' | 'shadowsocks chacha20') sing-box generate rand --base64 32 ;;
  hysteria2 | trojan | naive) sing-box generate rand --base64 16 ;;
  uuid) sing-box generate uuid ;;
  'reality keypair') sing-box generate reality-keypair ;;
  'reality shortid') sing-box generate rand --hex 8 ;;
  *)
    usage >&2
    exit 2
    ;;
esac
