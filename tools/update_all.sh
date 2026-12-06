#!/usr/bin/env bash
# GearForge One-Command Periodic Data Refresh, Verify & Deploy Pipeline
# Run this whenever WoW: Forever updates (new phases, items, quests, enchants, camping, or BiS lists).
set -euo pipefail

ROOT="/Users/tigerio/workspaces/wowaddons/GearForge"
cd "$ROOT"

echo "================================================================"
echo "  GearForge Automated Refresh Pipeline (WoW: Forever 1.60.1)"
echo "================================================================"

echo "==> Step 1/6: Compiling Forever dual-source BiS tables (Lv.20/30/40/50/60)..."
python3 "$ROOT/tools/sync_forever_bis.py"

echo "==> Step 2/6: Compiling gear, quests, milestones & 5-man dungeon drops..."
python3 "$ROOT/tools/build_gear_db.py"

echo "==> Step 3/6: Compiling 10-slot enchants (NIP-filtered) & consumables..."
luajit "$ROOT/tools/build_enchant_food_db.lua"

echo "==> Step 4/6: Compiling Forever camping, sleeping bag & 10 facilities..."
luajit "$ROOT/tools/build_camp_db.lua"

echo "==> Step 5/6: Compiling Forever transport network (flights, boats, zeppelins, tram, inns)..."
python3 "$ROOT/tools/build_transport_db.py"

echo "==> Step 6/6: Running all offline verification gates & deploying..."
bash "$ROOT/tools/deploy.sh"
