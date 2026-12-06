#!/usr/bin/env bash
# GearForge Release Packager
# Runs all 9 verification gates and builds a clean extract-and-play dist/GearForge-v<VERSION>.zip
set -euo pipefail

ROOT="/Users/tigerio/workspaces/wowaddons/GearForge"
cd "$ROOT"

VERSION="${1:-$(awk -F': ' '/^## Version:/{gsub(/\r/,"",$2); print $2}' GearForge/GearForge.toc)}"
if [[ -z "$VERSION" ]]; then
    echo "ERROR: Could not determine version from GearForge/GearForge.toc"
    exit 1
fi

echo "==> Running full 9-gate verification before packaging v${VERSION}..."
bash "$ROOT/tools/verify.sh"

mkdir -p "$ROOT/dist"
ZIP_PATH="$ROOT/dist/GearForge-v${VERSION}.zip"
rm -f "$ZIP_PATH"

echo "==> Building clean release archive: $ZIP_PATH"
zip -r -9 "$ZIP_PATH" GearForge \
    -x "*.DS_Store" \
    -x "*/.DS_Store" \
    -x "*/._*" \
    -x "*.bak" \
    -x "__MACOSX/*" > /dev/null

echo "==> Verifying archive structure & checksum..."
unzip -l "$ZIP_PATH" | head -n 12
TOTAL_FILES="$(unzip -Z1 "$ZIP_PATH" | grep -cv '/$')"
SIZE_H="$(du -h "$ZIP_PATH" | awk '{print $1}')"
SHA="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
echo "==> Release archive ready!"
echo "    File:   $ZIP_PATH"
echo "    Size:   $SIZE_H ($TOTAL_FILES files)"
echo "    SHA256: $SHA"
