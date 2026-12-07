#!/usr/bin/env bash
# GearForge One-Command Periodic Data Refresh, Verify & Deploy Pipeline
# Run this whenever WoW: Forever updates (new phases, items, quests, dungeons, raids, or BiS lists).
set -euo pipefail

ROOT="/Users/tigerio/workspaces/wowaddons/GearForge"
cd "$ROOT"

echo "================================================================"
echo "  GearForge 装备工坊 Automated Refresh Pipeline (WoW: Forever 1.60.1)"
echo "================================================================"

echo "==> Step 1/5: Building Forever phase exclusion index from Polestar_Codex..."
python3 "$ROOT/tools/build_gear_db.py"

echo "==> Step 2/5: Compiling Forever dual-source Pre-Raid PVE BiS tables (Lv.20/30/40/50/60)..."
python3 "$ROOT/tools/sync_forever_bis.py"

echo "==> Step 3/5: Compiling Forever PVE/PVP Sets, Ranks/BGs & PVP BiS (Lv.19/29/39/49/60)..."
python3 "$ROOT/tools/sync_forever_sets_and_pvp.py"

echo "==> Step 4/5: Finalizing gear, quests, milestones & 5-man/P1 drops..."
python3 "$ROOT/tools/build_gear_db.py"

echo "==> Step 5/5: Running all offline verification gates & deploying..."
bash "$ROOT/tools/deploy.sh"
