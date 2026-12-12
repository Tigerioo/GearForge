#!/usr/bin/env bash
# GearForge One-Command Periodic Data Refresh, Verify & Optional Deploy Pipeline
# Run this whenever WoW: Forever updates (new phases, items, quests, enchants, camping, or BiS lists).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$ROOT"

refresh=false
deploy=false
for option in "$@"; do
    case "$option" in
        --refresh) refresh=true ;;
        --deploy) deploy=true ;;
        *) echo "Usage: bash tools/update_all.sh [--refresh] [--deploy]" >&2; exit 2 ;;
    esac
done

# Source selection is read-only and independent from the deployment destination.
if [[ -z "${GEARFORGE_SOURCE_ADDONS:-}" ]]; then
    for source in "/Volumes/Transcend/Games" "/Volumes/TigerioM2Data/Game"; do
        addons="$source/World of Warcraft/_forever_/Interface/AddOns"
        if [[ -f "$addons/Polestar_ItemDB/Forever.lua" ]]; then
            export GEARFORGE_SOURCE_ADDONS="$addons"
            break
        fi
    done
fi
if [[ -z "${GEARFORGE_SOURCE_ADDONS:-}" || ! -d "$GEARFORGE_SOURCE_ADDONS" ]]; then
    echo "Set GEARFORGE_SOURCE_ADDONS to a readable Forever AddOns directory." >&2
    exit 1
fi
echo "Reading data from $GEARFORGE_SOURCE_ADDONS"

echo "================================================================"
echo "  GearForge Automated Refresh Pipeline (WoW: Forever 1.60.1)"
echo "================================================================"

echo "==> Step 1/6: Compiling Forever dual-source BiS tables (Lv.20/30/40/50/60)..."
if $refresh; then
    python3 "$ROOT/tools/sync_forever_bis.py" --refresh
else
    python3 "$ROOT/tools/sync_forever_bis.py"
fi

echo "==> Step 2/6: Compiling gear, quests, milestones & 5-man dungeon drops..."
python3 "$ROOT/tools/build_gear_db.py"

echo "==> Step 3/6: Compiling 10-slot enchants (NIP-filtered) & consumables..."
luajit "$ROOT/tools/build_enchant_food_db.lua"

echo "==> Step 4/6: Compiling Forever camping, sleeping bag & 10 facilities..."
luajit "$ROOT/tools/build_camp_db.lua"

echo "==> Step 5/6: Compiling Forever transport network (flights, boats, zeppelins, tram, inns)..."
python3 "$ROOT/tools/build_transport_db.py"

if $deploy; then
    echo "==> Step 6/6: Verifying and deploying..."
    bash "$ROOT/tools/deploy.sh"
else
    echo "==> Step 6/6: Verifying local build..."
    bash "$ROOT/tools/verify.sh"
fi
