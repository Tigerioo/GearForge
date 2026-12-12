"""Exercise source validation, atomic replacement and reproducible offline BiS builds."""
import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import sync_forever_bis as bis

with open(bis.CACHE_PATH, encoding="utf-8") as stream:
    data = json.load(stream)
bis.validate_sources(data)
data["fc"]["60"].pop(next(iter(data["fc"]["60"])))
try:
    bis.validate_sources(data)
except ValueError:
    pass
else:
    raise AssertionError("Missing source accepted")

with tempfile.TemporaryDirectory() as tmp:
    target = Path(tmp, "cache.json")
    target.write_text("old")
    try:
        with bis.atomic_text(target) as file:
            file.write("incomplete")
            raise RuntimeError("interrupted build")
    except RuntimeError:
        pass
    assert target.read_text() == "old" and list(Path(tmp).iterdir()) == [target]
    with bis.atomic_text(target) as file:
        file.write("complete")
    assert target.read_text() == "complete"

# Different weapon types per faction are stored as sparse arrays in Data_BIS.lua.
# Run the real LuaJIT exporter with both slot insertion orders, even on CI machines
# without the external addons. Generate enough unique items to exercise the full compiler.
fixture = """
function DF_NS.EnsureBISData()
    local levels = {}
    for _, lv in ipairs({20, 30}) do
        local specs = {}
        for i = 1, 28 do
            local base = 1000000 + lv * 10000 + i * 100
            local slots = {}
            for j, key in ipairs({"head", "neck", "chest", "waist", "legs", "hands", "feet"}) do
                slots[key] = {{base + j}, {base + j}}
            end
            local parts = {
                {"main-hand", {[2]={102, 3, "启示"}}}, {"two-hand", {{101, 3, "智力"}}},
                {"held", {[2]={201}}}, {"shield", {{202}}}, {"off-hand", {{203}, {203}}},
                {"ranged", {{301}, {301}}}, {"relic", {{302}, {302}}},
            }
            for j = 1, #parts do
                local part = parts[REVERSE and (#parts - j + 1) or j]
                slots[part[1]] = part[2]
            end
            specs[i] = {tspec="build"..i, slots=slots, rows={
                ["two-hand"]={{item=101}, {item=105, side="h"}, {item=103, src={note="联盟任务"}}, {item=106}},
                ["main-hand"]={{item=102}, {item=104, src={note="部落任务"}}, {item=107}},
            }}
        end
        levels[lv] = {classes={{slug="warrior", specs=specs}}}
    end
    return {levels=levels}
end
"""

with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp, "DungeonsForeverGear/Core/Data/Data_BIS.lua")
    source.parent.mkdir(parents=True)
    target, cache = Path(tmp, "BisTags.lua"), Path(tmp, "cache.json")
    cache.write_bytes(Path(bis.CACHE_PATH).read_bytes())
    original = json.loads(cache.read_bytes())
    results = []
    with patch.multiple(bis, ADDONS=tmp, CACHE_PATH=str(cache), OUT_LUA=str(target)), \
            patch.object(sys, "argv", ["sync_forever_bis.py"]), contextlib.redirect_stdout(io.StringIO()):
        for reverse in ("true", "false", "true"):
            source.write_text(f"local REVERSE = {reverse}\n" + fixture, encoding="utf-8")
            slots = bis.export_local_lv20_30()[0]["slots"]
            weapons = bis.merge_slot_picks(slots["16"], None, set())
            assert [(p["id"], p["side"], p["tier"]) for p in weapons["picks"]] == [
                (101, 1, 1), (102, 2, 1), (103, 0, 2), (104, 0, 2)]
            assert "联盟 智力" in weapons["ench"] and "部落 启示" in weapons["ench"]
            assert {p["id"] for p in slots["17"]["picks"]} == {201, 202, 203}
            assert [p["id"] for p in slots["18"]["picks"]] == [301, 302]
            bis.main()
            results.append((target.read_bytes(), cache.read_bytes()))
    assert results[0] == results[1] == results[2], "Non-deterministic offline BiS rebuild"
    compiled = json.loads(cache.read_bytes())
    assert all(original[k] == compiled[k] for k in ("fc", "fdb", "updated"))
    assert compiled["zh_sources"]["103"] == "联盟任务" and compiled["zh_sources"]["104"] == "部落任务"

# Refresh parsers must also retain the second weapon section when the first is full.
def fc_slot(name, ids):
    rows = "".join(f'<li class="bis-row"><a data-tip="{iid}"></a></li>' for iid in ids)
    return f'<section class="bis-slot" id="slot-{name}">{rows}</section>'


page = (fc_slot("two-hand", [1, 2, 3, 4]) + fc_slot("main-hand", [5, 6, 7]) +
        fc_slot("finger2", [12]) + fc_slot("finger", [10, 11]))
with patch.object(bis, "fetch_url", return_value=page):
    slots = bis.parse_foreverchanges_page(40, "warrior")
    assert [p["id"] for p in slots[16]["picks"]] == [1, 5, 2, 6]
    assert slots[12]["picks"][0]["id"] == 12
page = ('<h2>Every slot</h2><ul class="ssr-list"><li><b>Shield</b><a href="/item/1">A</a>'
        ' Next best: <a href="/item/2">B</a><a href="/item/3">C</a><a href="/item/4">D</a></li>'
        '<li><b>Off Hand</b><a href="/item/5">E</a></li></ul>')
with patch.object(bis, "fetch_url", return_value=page):
    assert [p["id"] for p in bis.parse_foreverdb_page("warrior")[17]["picks"]] == [1, 5, 2, 3]
print("==> Verified BiS sources, atomic replacement, slot aliases and three identical offline builds.")
