#!/usr/bin/env bash
# Usage: scripts/package-ipk.sh <app-dir> <output-dir>; builds a reproducible .ipk with tar, gzip and jq (timestamps from SOURCE_DATE_EPOCH, default HEAD's commit time).

set -euo pipefail
unset TAR_OPTIONS GZIP
export LC_ALL=C
umask 022

APP_DIR="$1"
OUT_DIR="$2"

require_tools() {
  local tool
  for tool in tar gzip jq find; do
    command -v "$tool" >/dev/null 2>&1 || { echo "error: $tool not found on PATH" >&2; exit 1; }
  done
  tar --version 2>/dev/null | grep -q 'GNU tar' || { echo "error: GNU tar is required for reproducible archives" >&2; exit 1; }
}

source_date_epoch() {
  if [ -n "${SOURCE_DATE_EPOCH:-}" ]; then
    echo "$SOURCE_DATE_EPOCH"
  elif git log -1 --format=%ct 2>/dev/null; then
    :
  else
    echo "error: not in a git checkout; set SOURCE_DATE_EPOCH" >&2
    exit 1
  fi
}

# Read appinfo field $1 and require it to match pattern $2, since it ends up in paths and the control file.
app_field() {
  local value
  value="$(jq -er --arg k "$1" '.[$k]' "$APP_DIR/appinfo.json")"
  [[ "$value" =~ $2 ]] || { echo "error: appinfo.json $1 '$value' is not valid" >&2; exit 1; }
  echo "$value"
}

# Directories 755, executables 755, everything else 644, and symlinks never followed: init/ runs as root.
normalize_modes() {
  find "$1" -type l -exec false {} + || { echo "error: symlinks are not allowed in the package" >&2; exit 1; }
  find "$1" -type d -exec chmod 755 {} +
  find "$1" -type f -perm -u+x -exec chmod 755 {} +
  find "$1" -type f ! -perm -u+x -exec chmod 644 {} +
}

# A tar.gz of directory $1's entries $3..., identical bytes for identical input.
deterministic_tgz() {
  local dir="$1" out="$2"
  shift 2
  tar --sort=name --format=gnu --owner=0 --group=0 --numeric-owner \
    --mtime="@$SOURCE_DATE_EPOCH" -C "$dir" -cf - "$@" | gzip -9n > "$out"
}

# Sum of regular file sizes, which is what the installer reserves; du would add filesystem-dependent directory sizes.
installed_size() {
  find "$1" -type f -printf '%s\n' | jq -s 'add // 0'
}

write_control() {
  printf 'Package: %s\nVersion: %s\nSection: misc\nPriority: optional\nArchitecture: all\nInstalled-Size: %s\nMaintainer: N/A <nobody@example.com>\nDescription: This is a webOS application.\nwebOS-Package-Format-Version: 2\nwebOS-Packager-Version: x.y.x\n' \
    "$ID" "$VERSION" "$(installed_size "$STAGE/data")" > "$STAGE/control/control"
  chmod 644 "$STAGE/control/control"
}

stage_data() {
  local apps="$STAGE/data/usr/palm/applications/$ID"
  local packages="$STAGE/data/usr/palm/packages/$ID"
  mkdir -p "$apps" "$packages"
  cp -R "$APP_DIR"/. "$apps"/
  jq -n --arg id "$ID" --arg version "$VERSION" '{id: $id, version: $version, app: $id}' > "$packages/packageinfo.json"
  normalize_modes "$STAGE/data"
}

# One ar member header and body in the layout ares-package writes: no trailing slash on the name, mode 100644, uid/gid 0.
ar_member() {
  local file="$1" name size
  name="$(basename "$file")"
  size="$(wc -c < "$file" | tr -d ' ')"
  printf '%-16s%-12s%-6s%-6s%-8s%-10s`\n' "$name" "$SOURCE_DATE_EPOCH" 0 0 100644 "$size"
  cat "$file"
  if [ $((size % 2)) -eq 1 ]; then
    printf '\n'
  fi
}

write_ipk() {
  {
    printf '!<arch>\n'
    ar_member "$STAGE/debian-binary"
    ar_member "$STAGE/control.tar.gz"
    ar_member "$STAGE/data.tar.gz"
  } > "$1"
}

require_tools
SOURCE_DATE_EPOCH="$(source_date_epoch)"
export SOURCE_DATE_EPOCH
ID="$(app_field id '^[a-z0-9]+(\.[a-z0-9]+)+$')"
VERSION="$(app_field version '^[0-9]+\.[0-9]+\.[0-9]+$')"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/control" "$OUT_DIR"

stage_data
write_control
printf '2.0\n' > "$STAGE/debian-binary"
deterministic_tgz "$STAGE/control" "$STAGE/control.tar.gz" control
deterministic_tgz "$STAGE/data" "$STAGE/data.tar.gz" usr

IPK="$OUT_DIR/${ID}_${VERSION}_all.ipk"
write_ipk "$STAGE/ipk.tmp"
mv -f "$STAGE/ipk.tmp" "$IPK"
echo "$IPK"
