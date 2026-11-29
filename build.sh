#!/usr/bin/env bash
# Usage: ./build.sh [output-dir] (default: dist); needs bun, node, GNU tar, gzip, jq and git, and no npm packaging tool.

set -euo pipefail
cd "$(dirname "$0")"

OUT_DIR="${1:-dist}"

# The committed PNGs are what ships; RENDER_ICONS=1 regenerates them, which changes bytes with the rsvg version.
if [ "${RENDER_ICONS:-0}" = 1 ]; then
  rsvg-convert -w 80 -h 80 assets/icon.svg -o app/icon.png
  rsvg-convert -w 130 -h 130 assets/icon.svg -o app/largeIcon.png
fi

# Build the DNS filter bundle
DNS_INIT_SOURCE="dns-filter/scripts/tv-handoff.sh"
DNS_INIT_TARGET="app/init/nospy-dns-filter.sh"
DNS_BUNDLE_TARGET="app/init/nospy-dns-filter.js"
rm -f "$DNS_INIT_TARGET" "$DNS_BUNDLE_TARGET"
if [ ! -f dns-filter/package.json ]; then
    echo "error: dns-filter/package.json not found; the DNS filter source is required to build a package" >&2
    exit 1
fi
if ! command -v bun >/dev/null 2>&1; then
    echo "error: Bun not found on PATH, so the DNS filter bundle cannot be built" >&2
    echo "       Install Bun $(jq -r '.packageManager' dns-filter/package.json | sed 's/^bun@//') (https://bun.sh); CI installs it from a checksummed release zip" >&2
    exit 1
fi
(cd dns-filter && bun install --frozen-lockfile && bun run build)
cp "$DNS_INIT_SOURCE" "$DNS_INIT_TARGET"
cp dns-filter/dist/nospy-dns-filter.js "$DNS_BUNDLE_TARGET"
chmod 755 "$DNS_INIT_TARGET"
chmod 644 "$DNS_BUNDLE_TARGET"
for dns_artifact in "$DNS_INIT_TARGET" "$DNS_BUNDLE_TARGET"; do
    if [ ! -s "$dns_artifact" ]; then
        echo "error: $dns_artifact is missing or empty; refusing to package" >&2
        exit 1
    fi
done
echo "DNS filter bundle included"

# run-parts only runs executable files; only the scripts get the bit, never the JS.
chmod +x app/init/nospy-*.sh app/init/nospy-upnpd-stub

# Only tracked files plus the two generated DNS files may ship, so a local build matches CI and carries no leftovers.
stray="$(git ls-files --others -- app | grep -v -x -F -e "$DNS_INIT_TARGET" -e "$DNS_BUNDLE_TARGET" || true)"
if [ -n "$stray" ]; then
    echo "error: untracked or ignored files under app/ would be packaged:" >&2
    echo "$stray" >&2
    exit 1
fi

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

scripts/package-ipk.sh app "$OUT_DIR"

echo
echo "sha256 (needed for the Homebrew Channel remote install; a rebuild of the same commit gives the same hash):"
sha256sum "$OUT_DIR"/*.ipk 2>/dev/null || shasum -a 256 "$OUT_DIR"/*.ipk
