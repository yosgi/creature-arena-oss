#!/usr/bin/env python3
"""Extend the committed first-100 roster with Gen 1 species 101-151.

Run with --csv-dir pointing to PokéAPI's data/v2/csv and --archive pointing
to a local SpriteCollab snapshot. The archive is a local input, never bundled.
The existing 001-100 content is preserved, including its hand tuned moves.
"""

import argparse
import collections
import csv
import json
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
ROSTER = ROOT / "data/roster_001_151.json"
TYPES = {1: "normal", 2: "fighting", 3: "flying", 4: "poison", 5: "ground", 6: "rock", 7: "bug", 8: "ghost", 9: "steel", 10: "fire", 11: "water", 12: "grass", 13: "electric", 14: "psychic", 15: "ice", 16: "dragon", 17: "dark", 18: "fairy"}
COLORS = {"normal": "d3c5a4", "fighting": "d98b76", "flying": "a7c8ea", "poison": "bd83cc", "ground": "c9a979", "rock": "a8a18d", "bug": "9fc46b", "ghost": "9b92c8", "steel": "a5b9c1", "fire": "ee9d5a", "water": "83c5df", "grass": "7ed39c", "electric": "f3d15c", "psychic": "eaa0c9", "ice": "b5e7e7", "dragon": "8f95dc", "dark": "77798f", "fairy": "edb7dc"}
ZH_TYPES = {"normal": "一般", "fighting": "格斗", "flying": "飞行", "poison": "毒", "ground": "地面", "rock": "岩石", "bug": "虫", "ghost": "幽灵", "steel": "钢", "fire": "火", "water": "水", "grass": "草", "electric": "电", "psychic": "超能力", "ice": "冰", "dragon": "龙", "dark": "恶", "fairy": "妖精"}
ROLE_OVERRIDES = {"hitmonlee": "speedster", "hitmonchan": "all_rounder", "lickitung": "defender", "chansey": "supporter", "tangela": "defender", "kangaskhan": "all_rounder", "mr-mime": "supporter", "scyther": "speedster", "jynx": "attacker", "electabuzz": "attacker", "magmar": "attacker", "pinsir": "all_rounder", "tauros": "speedster", "magikarp": "all_rounder", "lapras": "defender", "ditto": "all_rounder", "eevee": "all_rounder", "jolteon": "speedster", "flareon": "attacker", "porygon": "attacker", "omanyte": "defender", "kabuto": "speedster", "aerodactyl": "speedster", "snorlax": "defender", "articuno": "attacker", "zapdos": "attacker", "moltres": "attacker", "dratini": "all_rounder", "mewtwo": "attacker", "mew": "supporter"}
TIERS = {
    "common": {"exeggcute", "cubone", "koffing", "rhyhorn", "horsea", "goldeen", "staryu", "magikarp"},
    "rare": {"chansey", "kangaskhan", "scyther", "pinsir", "lapras", "ditto", "eevee", "jolteon", "flareon", "porygon", "omanyte", "kabuto", "aerodactyl", "snorlax", "dratini"},
    "legendary": {"articuno", "zapdos", "moltres", "mewtwo", "mew"},
}


def rows(csv_dir, name):
    with (csv_dir / (name + ".csv")).open(newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def json_write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def legacy_role(unite_role):
    return {"attacker": "ranged", "speedster": "melee", "all_rounder": "melee", "defender": "tank", "supporter": "support"}[unite_role]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--csv-dir", type=Path, required=True)
    ap.add_argument("--archive", type=Path, required=True)
    args = ap.parse_args()
    source = ROOT / "data/roster_001_100.json"
    roster = json.loads(source.read_text())
    old_forms = {f["dex"]: f for f in roster["forms"]}
    species = {int(r["id"]): r for r in rows(args.csv_dir, "pokemon_species") if int(r["id"]) <= 151}
    names = collections.defaultdict(dict)
    for r in rows(args.csv_dir, "pokemon_species_names"):
        n = int(r["pokemon_species_id"])
        if n <= 151:
            names[n][int(r["local_language_id"])] = r["name"]
    pokemon_rows = {int(r["species_id"]): r for r in rows(args.csv_dir, "pokemon") if r["is_default"] == "1" and int(r["species_id"]) <= 151}
    pokemon = {n: int(r["id"]) for n, r in pokemon_rows.items()}
    ptype = collections.defaultdict(dict)
    for r in rows(args.csv_dir, "pokemon_types"):
        ptype[int(r["pokemon_id"])][int(r["slot"])] = int(r["type_id"])
    stats = collections.defaultdict(dict)
    for r in rows(args.csv_dir, "pokemon_stats"):
        stats[int(r["pokemon_id"])][int(r["stat_id"])] = int(r["base_stat"])
    # The engine has a linear evolution stage. Eevee -> Vaporeon is the
    # default battle path; Jolteon and Flareon are independently hatchable.
    # Every dex form remains playable. Later-gen baby forms are out of scope.
    root_of = {}
    for n in range(1, 152):
        cur = n
        if n in (135, 136):
            root_of[n] = n
            continue
        while species[cur]["evolves_from_species_id"]:
            parent = int(species[cur]["evolves_from_species_id"])
            if parent not in species:
                break
            cur = parent
        root_of[n] = cur
    families = collections.defaultdict(list)
    for n in range(1, 152):
        families[root_of[n]].append(n)
    content = json.loads((ROOT / "data/i18n/content.json").read_text())
    identity_index = json.loads((ROOT / "data/identity/index.json").read_text())
    egg_pools = json.loads((ROOT / "data/egg_pools.json").read_text())
    new_families = {species[root]["identifier"] for root in families if root > 100}
    identity_index["families"] = [fid for fid in identity_index["families"] if fid not in new_families]
    for tier in egg_pools["tiers"].values():
        tier["families"] = [fid for fid in tier["families"] if fid not in new_families]
    with zipfile.ZipFile(args.archive) as archive:
        archive_names = set(archive.namelist())
        for n in range(101, 152):
            s = species[n]
            slug = s["identifier"]
            root = root_of[n]
            family_nums = families[root]
            stage = family_nums.index(n) + 1
            p = pokemon[n]
            main_type = TYPES[ptype[p][1]]
            second_type = TYPES[ptype[p][2]] if 2 in ptype[p] else ""
            family = species[root]["identifier"]
            form = {"dex": n, "id": slug, "name_en": names[n].get(9, slug.title()), "name_zh": names[n].get(12, names[n].get(9, slug.title())), "type": main_type, "secondary_type": second_type, "family_id": family, "stage": stage, "max_stage": len(family_nums), "sprite_dir": "res://assets/pokemon/" + slug}
            roster["forms"].append(form)
            content["en"][f"pokemon.{family}.stage{stage}"] = form["name_en"]
            content["zh_CN"][f"pokemon.{family}.stage{stage}"] = form["name_zh"]
            prefix = f"SpriteCollab-master/sprite/{n:04}/"
            file_names = {x[len(prefix):] for x in archive_names if x.startswith(prefix) and "/" not in x[len(prefix):]}
            if "AnimData.xml" not in file_names:
                raise ValueError(f"{n} {slug}: no AnimData.xml")
            target = ROOT / "assets/pokemon" / slug
            target.mkdir(parents=True, exist_ok=True)
            xml = b"\n".join(line.replace(b"\t", b"    ").rstrip() for line in archive.read(prefix + "AnimData.xml").replace(b"\r\n", b"\n").splitlines()) + b"\n"
            (target / "AnimData.xml").write_bytes(xml)
            if "credits.txt" in file_names:
                (target / "credits.txt").write_bytes(archive.read(prefix + "credits.txt").replace(b"\r\n", b"\n"))
            entries = {a.findtext("Name"): a.findtext("CopyOf") or a.findtext("Name") for a in ET.fromstring(xml).findall(".//Anim") if a.findtext("Name")}
            for choices in (("Idle", "Walk"), ("Walk",), ("Attack",), ("Pain", "Hurt", "Cringe", "Idle"), ("HitGround", "Faint", "Sleep", "Idle")):
                for candidate in choices:
                    if candidate not in entries:
                        continue
                    actual = candidate
                    seen = set()
                    while entries.get(actual, actual) != actual and actual not in seen:
                        seen.add(actual)
                        actual = entries[actual]
                    file_name = actual + "-Anim.png"
                    if file_name in file_names:
                        (target / file_name).write_bytes(archive.read(prefix + file_name))
                        break
                else:
                    raise ValueError(f"{n} {slug}: missing {choices}")
    # Extend the existing Voltorb line across the old 100-form cutoff.
    old_forms[100]["max_stage"] = 2
    voltorb = roster["creatures"]["voltorb"]
    voltorb["evolution"]["max_stage"] = 2
    voltorb["evolution"]["stages"].append({"stage": 2, "hp_mult": 1.25, "attack_mult": 1.2, "defense_mult": 1.12, "speed_mult": 1.13, "move_overrides": {}, "name_key": "pokemon.voltorb.stage2", "form_id": "electrode", "sprite_dir": "res://assets/pokemon/electrode", "role": "ranged", "preferred_range": 150, "visual_scale": 1.02})
    voltorb_identity_path = ROOT / "data/identity/voltorb.json"
    voltorb_identity = json.loads(voltorb_identity_path.read_text())
    voltorb_identity["forms"]["electrode"] = {"stage": 2, "role_source": "project", "stance": "skirmisher", "preferred_range": 145, "audit": {"design": False, "implemented": False, "auto_verified": "", "phone_verified": False}}
    json_write(voltorb_identity_path, voltorb_identity)
    # New families use the existing type move vocabulary. This makes each
    # species battle ready without claiming a bespoke identity rule exists.
    for root, nums in sorted(families.items()):
        if root <= 100:
            continue
        fid = species[root]["identifier"]
        p = pokemon[root]
        s = stats[p]
        typ = TYPES[ptype[p][1]]
        role = ROLE_OVERRIDES.get(fid)
        if role is None:
            role = "defender" if s[1] + s[3] >= 165 else ("supporter" if typ in ("grass", "psychic", "fairy") and s[4] >= s[2] else ("speedster" if s[2] > s[4] * 1.15 and s[6] >= 65 else "attacker"))
        style = legacy_role(role)
        bolt = f"roster_{typ}_bolt"
        claw = f"roster_{typ}_claw"
        if style == "melee":
            move_ids = ["scratch", claw]
        elif style == "tank":
            move_ids = ["tackle", bolt]
        elif style == "support":
            move_ids = [bolt, "roster_recover"]
        else:
            move_ids = ["quick_attack", bolt]
        # Magikarp remains weak; evolving to Gyarados is its main power spike.
        if fid == "magikarp":
            move_ids = ["tackle", "roster_water_bolt"]
        stages = []
        for idx, n in enumerate(nums):
            stage = idx + 1
            form = species[n]["identifier"]
            scale = round(max(0.72, min(1.55, 0.76 + float(pokemon_rows[n]["height"]) / 45.0)), 2)
            st = {"stage": stage, "hp_mult": 1.0 if stage == 1 else (1.17 if len(nums) == 2 else (1.12 if stage == 2 else 1.3)), "attack_mult": 1.0 if stage == 1 else (1.14 if len(nums) == 2 else (1.09 if stage == 2 else 1.22)), "defense_mult": 1.0 if stage == 1 else (1.14 if len(nums) == 2 else (1.09 if stage == 2 else 1.22)), "speed_mult": 1.0 if stage == 1 else (1.05 if len(nums) == 2 else (1.03 if stage == 2 else 1.06)), "move_overrides": {}, "name_key": f"pokemon.{fid}.stage{stage}", "form_id": form, "role": style, "preferred_range": 65 if style == "melee" else (95 if style == "tank" else 145), "visual_scale": scale}
            if stage > 1:
                st["sprite_dir"] = "res://assets/pokemon/" + form
                st["signature"] = f"roster_{typ}_ultimate_plus"
                st["move_overrides"][bolt] = f"roster_{typ}_bolt_plus"
                if fid == "eevee" and form == "vaporeon":
                    st["type"] = "water"
                    st["signature"] = "roster_water_ultimate_plus"
                    st["move_overrides"] = {move_ids[0]: "roster_water_bolt", move_ids[1]: "roster_recover"}
                if fid == "magikarp" and form == "gyarados":
                    st.update({"hp_mult": 2.25, "attack_mult": 2.0, "defense_mult": 1.5, "speed_mult": 1.3})
                    st["move_overrides"] = {"tackle": "roster_water_claw", "roster_water_bolt": "roster_water_bolt_plus"}
            stages.append(st)
        hp, atk, defense, spa, speed = s[1], s[2], s[3], s[4], s[6]
        first_scale = stages[0]["visual_scale"]
        roster["creatures"][fid] = {"display_name": names[root].get(9, fid.title()).upper(), "type": typ, "max_hp": round(140 + hp * 0.8), "attack": round(8 + max(atk, spa) * 0.07), "defense": round(7 + defense * 0.07), "speed": round(49 + speed * 0.45), "radius": round(17 * first_scale), "visual_scale": first_scale, "preferred_range": stages[0]["preferred_range"], "moves": move_ids, "sprite_dir": "res://assets/pokemon/" + fid, "placeholder_color": COLORS[typ], "signature": f"roster_{typ}_ultimate", "role": style, "unite_role": role, "partner_skill": "roster_" + {"ranged": "volley", "melee": "dash", "tank": "guard", "support": "heal"}[style], "evolution": {"max_stage": len(nums), "stages": stages}}
        identity_index["families"].append(fid)
        stance = {"ranged": "mobile_poke", "melee": "bruiser", "tank": "guardian", "support": "controller"}[style]
        identity = {"family_id": fid, "role": role, "batch": "e", "forms": {species[n]["identifier"]: {"stage": idx + 1, "role_source": "project", "stance": stance, "preferred_range": stages[idx]["preferred_range"], "audit": {"design": False, "implemented": False, "auto_verified": "", "phone_verified": False}} for idx, n in enumerate(nums)}, "identities": {}, "vfx_profiles": {}, "sfx_sounds": {}}
        json_write(ROOT / "data/identity" / (fid + ".json"), identity)
        tier = next((t for t, fs in TIERS.items() if fid in fs), "uncommon")
        egg_pools["tiers"][tier]["families"].append(fid)
    # The new types lacked template attacks in the first-100 batch.
    vfx = {"flying": "res://assets/effects/spells/magic_ray.png", "ice": "res://assets/effects/spells/water_bolt.png", "dragon": "res://assets/effects/spells/fireball.png", "steel": "res://assets/effects/spells/magic_ray.png"}
    for typ in ("flying", "ice", "dragon", "steel"):
        tex = vfx[typ]
        for suffix, power in (("bolt", 15), ("bolt_plus", 19)):
            mid = f"roster_{typ}_{suffix}"
            roster["moves"][mid] = {"display_name": typ.upper() + " " + ("BURST" if suffix.endswith("plus") else "BOLT"), "type": typ, "kind": "projectile", "power": power, "range": 205, "windup": 0.45, "cooldown": 2.2, "projectile_speed": 255, "vfx": tex, "sfx": "hit_light"}
        roster["moves"][f"roster_{typ}_claw"] = {"display_name": typ.upper() + " STRIKE", "type": typ, "kind": "melee", "power": 17, "range": 48, "windup": 0.35, "cooldown": 1.3, "vfx": "res://assets/effects/particles/slash_02.png", "sfx": "hit_light"}
        for suffix, power in (("ultimate", 43), ("ultimate_plus", 54)):
            mid = f"roster_{typ}_{suffix}"
            roster["moves"][mid] = {"display_name": typ.upper() + " " + ("NOVA" if suffix.endswith("plus") else "STORM"), "type": typ, "kind": "signature", "shape": "circle", "power": power, "range": 260, "radius": 74 if suffix == "ultimate" else 86, "windup": 1.2, "vfx": tex, "sfx": "hit_heavy"}
    for mid, move in roster["moves"].items():
        if mid not in content["en"] and "move." + mid not in content["en"]:
            content["en"]["move." + mid] = move["display_name"].title()
            typ = move.get("type", "normal")
            suffix = mid.rsplit("_", 1)[-1]
            content["zh_CN"]["move." + mid] = ZH_TYPES.get(typ, "一般") + {"bolt": "弹", "plus": "强化", "claw": "突击", "ultimate": "风暴"}.get(suffix, "招式")
    # All five legendary species remain in their own color/time tier, with a
    # low chance only for high-quality three-win groups.
    egg_pools["content_version"] = "2026-10-21-gen1-151"
    egg_pools["tiers"]["legendary"].update({"weight": 0.01, "hatch_sec": 28800, "stars": 4})
    egg_pools["empty_pool_cycle"] = ["rare", "uncommon", "common", "legendary"]
    for row in egg_pools["quality_weights"]:
        q = int(row["min"])
        chance = 0.0 if q < 4 else (0.005 if q < 6 else 0.01)
        base_common = 0.7 if q < 2 else (0.6 if q < 4 else (0.5 if q < 6 else 0.4))
        row["weights"]["common"] = round(base_common - chance, 3)
        row["weights"]["legendary"] = chance
    roster["forms"].sort(key=lambda f: f["dex"])
    assert [f["dex"] for f in roster["forms"]] == list(range(1, 152))
    assert set(content["en"]) == set(content["zh_CN"])
    json_write(ROSTER, roster)
    json_write(ROOT / "data/i18n/content.json", content)
    json_write(ROOT / "data/identity/index.json", identity_index)
    json_write(ROOT / "data/egg_pools.json", egg_pools)
    print(f"Wrote {len(roster['forms'])} forms, {len(identity_index['families'])} families")


if __name__ == "__main__":
    main()
