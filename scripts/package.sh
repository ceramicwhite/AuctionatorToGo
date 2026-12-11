#!/usr/bin/env bash
# Builds dist/AuctionatorToGo-<version>.zip: one top-level folder, AuctionatorToGo/ (the addon), ready to unzip into
# World of Warcraft\<flavor>\Interface\AddOns on any OS.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
toc="$root/AuctionatorToGo/AuctionatorToGo.toc"
version="$(sed -n 's/^## Version: *//p' "$toc" | tr -d '\r')"
out="$root/dist/AuctionatorToGo-$version.zip"

# Every file the TOC loads must exist, or the addon would load half-built.
missing=0
while IFS= read -r f; do
  p="${f//\\//}"   # the TOC uses WoW-style backslashes
  [ -f "$root/AuctionatorToGo/$p" ] || { echo "TOC lists a missing file: $f" >&2; missing=1; }
done < <(grep -v '^#' "$toc" | grep -v '^[[:space:]]*$' | tr -d '\r')
[ "$missing" = 0 ] || exit 1

mkdir -p "$root/dist"
rm -f "$out"
(cd "$root" && zip -rqX "$out" AuctionatorToGo -x '*.DS_Store' -x '*luac.out')
echo "$out"
unzip -l "$out" | tail -1
