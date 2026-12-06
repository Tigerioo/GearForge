#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/tigerio/workspaces/wowaddons/GearForge"
SRC="$ROOT/GearForge"
DST_ADDONS="/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
DST="$DST_ADDONS/GearForge"
BACKUP_ROOT="$ROOT/.backups"

if [[ ! -d "$DST_ADDONS" ]]; then
    echo "ERROR: Target _forever_ AddOns directory not found: $DST_ADDONS"
    exit 1
fi

# Strictly run all 9 offline verification gates before touching target AddOns
bash "$ROOT/tools/verify.sh"

# Backup existing GearForge folder if present (never touches WTF/ or CraftForge or other addons!)
if [[ -d "$DST" ]]; then
    ts="$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$BACKUP_ROOT"
    cp -R "$DST" "$BACKUP_ROOT/GearForge_$ts"
    echo "==> Backed up existing GearForge addon to $BACKUP_ROOT/GearForge_$ts"
fi

echo "==> Syncing $SRC -> $DST"
rsync -a --delete --exclude=".DS_Store" "$SRC/" "$DST/"

echo "==> Verifying synced files..."
diff -rq --exclude=".DS_Store" "$SRC" "$DST"
echo "==> Deploy complete! Restart WoW: Forever once to enable GearForge (thereafter /reload works)."
