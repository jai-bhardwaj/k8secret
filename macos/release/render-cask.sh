#!/usr/bin/env bash
# Write the Homebrew files for the renamed app into a checkout of the tap.
# Changes files there and nothing else: look at them, then commit by hand.
#
#   ./macos/release/render-cask.sh <version> <sha256 of the dmg> <tap checkout>
#
# Homebrew's rename rules (docs.brew.sh/Rename-A-Formula): the cask file gets the
# new name, the old file goes, and cask_renames.json maps old to new.

set -euo pipefail

USAGE="Usage: ./render-cask.sh <version> <sha256> <tap checkout>"
VERSION="${1:?$USAGE}"
SHA="${2:?$USAGE}"
TAP="${3:?$USAGE}"
HERE="$(cd "$(dirname "$0")" && pwd)"

[[ "$SHA" =~ ^[a-f0-9]{64}$ ]] || { echo "Not a sha256: $SHA" >&2; exit 1; }
[[ -d "$TAP/Casks" ]] || { echo "No Casks folder in $TAP" >&2; exit 1; }
[[ ! -e "$TAP/cask_renames.json" ]] \
    || { echo "$TAP/cask_renames.json exists already; edit it by hand." >&2; exit 1; }

NAME="$(sed -n 's/.*static let appName = "\(.*\)".*/\1/p' "$HERE/../Sources/K8Secret/AppConstants.swift")"
TOKEN="$(printf '%s' "$NAME" | tr '[:upper:]' '[:lower:]')"

sed -e "s/__NAME__/$NAME/g" -e "s/__TOKEN__/$TOKEN/g" \
    -e "s/__VERSION__/$VERSION/g" -e "s/__SHA256__/$SHA/g" \
    "$HERE/cask.rb.template" > "$TAP/Casks/$TOKEN.rb"
rm -f "$TAP/Casks/k8secret.rb"
printf '{\n  "k8secret": "%s"\n}\n' "$TOKEN" > "$TAP/cask_renames.json"

echo "Wrote Casks/$TOKEN.rb and cask_renames.json, removed Casks/k8secret.rb."
