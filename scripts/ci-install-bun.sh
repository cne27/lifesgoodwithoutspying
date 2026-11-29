#!/usr/bin/env bash
# Install the pinned Bun from its release zip, checked against a pinned SHA-256 (no setup action, no cache), and put it on PATH.

set -euo pipefail

BUN_VERSION="1.3.14"
# sha256 of bun-linux-x64-baseline.zip for bun-v1.3.14, from the release's asset digest; baseline runs on every x64 CPU.
BUN_SHA256="a063908ae08b7852ca10939bbdc6ceed3ddabce8fb9402dce83d65d73b36e6c7"

expected="bun@$BUN_VERSION"
actual="$(jq -r '.packageManager' dns-filter/package.json)"
if [ "$actual" != "$expected" ]; then
  echo "error: dns-filter/package.json pins $actual but this script installs $expected; update both together" >&2
  exit 1
fi

dest="${RUNNER_TEMP:?RUNNER_TEMP must be set}/bun"
mkdir -p "$dest"
curl -fsSL -o "$dest/bun.zip" "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/bun-linux-x64-baseline.zip"
echo "${BUN_SHA256}  $dest/bun.zip" | sha256sum -c -
unzip -q "$dest/bun.zip" -d "$dest"
echo "$dest/bun-linux-x64-baseline" >> "${GITHUB_PATH:?GITHUB_PATH must be set}"
