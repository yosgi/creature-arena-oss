# Builds data/moves_canon.json and data/i18n/moves.json from the PokeAPI cache and the specs, and
# corrects roster roles where needed.
#   python3 -I build_moves.py <cache_root> <learnsets_derived.json> <tools_dir> <repo_root>
import json
import os
import sys

cache_root, derived_path, tools_dir, repo = sys.argv[1:5]


def load_spec(name):
    ns = {}
    with open(os.path.join(tools_dir, name), encoding="utf-8") as fh:
        exec(fh.read(), ns)
    return ns


SM = load_spec("spec_moves.py")
SF = load_spec("spec_families.py")
MOVES = SM["MOVES"]
EFF = SM["EFFECTIVE_POWER"]
FAMILIES = SF["FAMILIES"]
BATCH1 = SF["BATCH1"]
ROLE_FIXES = SF["ROLE_FIXES"]
BATCH1_MOVES = set(SF["BATCH1_MOVES"])

derived = json.load(open(derived_path))["forms"]
roster_path = os.path.join(repo, "data/roster_001_100.json")
roster = json.load(open(roster_path, encoding="utf-8"))
forms_by_id = {f["id"]: f for f in roster["forms"]}

GAME_ORDER = ["scarlet-violet", "brilliant-diamond-shining-pearl"]
KIND = {"P": "projectile", "M": "melee", "S": "status", "H": "heal", "PR": "protect", "F": "field",
        "SIG": "signature", "D": "dash", "V": "volley", "G": "guard", "PH": "heal"}
SMALL_OK = {"P", "M", "S", "H", "PR", "F"}
PARTNER_OK = {"D", "V", "G", "PH", "S", "F"}
TYPE_SPEED = {"normal": 330, "fire": 290, "water": 300, "grass": 285, "electric": 360, "bug": 310,
              "poison": 260, "ground": 240, "rock": 230, "psychic": 320, "ghost": 300, "fairy": 300,
              "fighting": 300, "flying": 340, "ice": 320, "dragon": 300, "dark": 300, "steel": 330}
TEX = "res://assets/effects/"
TYPE_TEX = {"normal": "spells/pure_bolt_2.png", "fire": "spells/fireball.png", "water": "spells/water_bolt.png",
            "grass": "spells/plant_missle.png", "electric": "spells/light_bolt.png", "bug": "spells/wind_bolt.png",
            "poison": "spells/water_orb.png", "ground": "spells/rock_sling.png", "rock": "spells/rock_sling.png",
            "psychic": "spells/magic_orb.png", "ghost": "spells/darkness_orb.png", "fairy": "spells/bolt_of_purity.png",
            "fighting": "spells/arcane_bolt.png", "flying": "spells/wind_bolt.png", "ice": "spells/ice_lance.png",
            "dragon": "spells/black_and_white_ray.png", "dark": "spells/darkness_bolt.png", "steel": "spells/black_and_white_sparks.png"}
MELEE_TEX = {"fire": "particles/flame_02.png", "electric": "particles/spark_02.png", "fighting": "particles/slash_04.png",
             "ghost": "particles/twirl_02.png", "dark": "particles/twirl_03.png", "poison": "particles/smoke_03.png",
             "water": "particles/circle_02.png", "ice": "particles/star_03.png", "grass": "particles/slash_03.png",
             "dragon": "particles/slash_01.png", "steel": "particles/scratch_01.png"}
ST_EN = {"paralysis": "Paralysis", "sleep": "Sleep", "slow": "Slowed", "burn": "Burned", "poisoned": "Poisoned",
         "toxic": "Badly Poisoned", "mark": "Marked (takes more damage)", "regen": "Regenerating", "protect": "Protect",
         "attack_up_1": "Attack Up", "attack_up_2": "Attack Sharply Up", "defense_up_1": "Defense Up",
         "defense_up_2": "Defense Sharply Up", "speed_up_2": "Speed Sharply Up", "crit_up_2": "Crit Rate Up",
         "attack_down_1": "Attack Down", "defense_down_1": "Defense Down", "speed_down_1": "Speed Down"}
ST_ZH = {"paralysis": "麻痹", "sleep": "睡眠", "slow": "减速", "burn": "灼伤", "poisoned": "中毒",
         "toxic": "剧毒", "mark": "被标记（受到的伤害提高）", "regen": "持续回复", "protect": "守护",
         "attack_up_1": "攻击提升", "attack_up_2": "攻击大幅提升", "defense_up_1": "防御提升",
         "defense_up_2": "防御大幅提升", "speed_up_2": "速度大幅提升", "crit_up_2": "暴击率提升",
         "attack_down_1": "攻击下降", "defense_down_1": "防御下降", "speed_down_1": "速度下降"}
TERRAIN_EN = {"grass": "Grassy Field", "water": "Water Field"}
TERRAIN_ZH = {"grass": "青草场地", "water": "水流场地"}
EXISTING_STATUSES = {"slow", "regen", "burn", "mark", "taunt", "poisoned", "attack_up_1", "attack_up_2", "defense_up_1", "defense_up_2", "speed_up_2", "crit_up_2", "attack_down_1", "defense_down_1", "speed_down_1", "paralysis", "sleep", "stun", "protect", "toxic"}

# How canon mechanics map to real time; Chinese text shipped in the move data
SPECIAL_NOTES = {
    "solar-beam": "原作蓄力一回合 → 本作较长前摇。",
    "future-sight": "原作两回合后命中 → 本作 1.8 秒预警后落下。",
    "fly": "原作两回合飞翔 → 伙伴短暂升空后突进（前摇 0.5 秒）。",
    "dig": "原作两回合钻地 → 伙伴短暂潜地后突进（前摇 0.5 秒）。",
    "frenzy-plant": "原作下一回合无法行动 → 由绝招 CD 体现，不另设硬直。",
    "hydro-cannon": "原作下一回合无法行动 → 由绝招 CD 体现，不另设硬直。",
    "flare-blitz": "原作反作用伤害未实现；10% 灼伤不实现。",
    "brave-bird": "原作反作用伤害未实现。",
    "wave-crash": "原作反作用伤害未实现。",
    "wild-charge": "原作反作用伤害未实现。",
    "take-down": "原作反作用伤害未实现。",
    "superpower": "原作自身攻击 / 防御下降未实现，以较长 CD 体现。",
    "close-combat": "原作自身防御 / 特防下降未实现。",
    "overheat": "原作自身特攻大幅下降未实现。",
    "leaf-storm": "原作自身特攻大幅下降未实现。",
    "hammer-arm": "原作自身速度下降未实现，以较长 CD 体现。",
    "synthesis": "原作随天气回复 50% → 本作固定回复少量 HP（实时可多次使用）。",
    "moonlight": "原作随天气回复 50% → 本作固定回复少量 HP（实时可多次使用）。",
    "recover": "原作回复 50% → 本作固定回复少量 HP（实时可多次使用）。",
    "slack-off": "原作回复 50% → 本作固定回复少量 HP（实时可多次使用）。",
    "roost": "原作回复 50% 并失去飞行属性 → 本作只保留回复。",
    "protect": "原作完全防守、连续使用易失败 → 本作 1.2 秒可见屏障 + 9 秒 CD。",
    "grassy-terrain": "原作 5 回合场地 → 沿用本作青草场地与其持续时间。",
    "rain-dance": "原作 5 回合下雨 → 映射为本作水流场地（天气沿用地形系统）。",
    "fire-spin": "原作束缚 4～5 回合 → 本作命中附加灼伤持续伤害。",
    "sand-tomb": "原作束缚 4～5 回合 → 本作附加减速。",
    "dynamic-punch": "原作必定混乱 → 本作「混乱」统一映射为减速（脚步不稳）。",
    "hurricane": "原作 30% 混乱 → 本作映射为短暂减速。",
    "hypnosis": "原作睡眠 1～3 回合 → 本作 1.8 秒睡眠，结束后有免疫窗口。",
    "sing": "原作睡眠 1～3 回合 → 本作 1.8 秒睡眠，结束后有免疫窗口。",
    "sleep-powder": "原作睡眠 1～3 回合 → 本作 1.8 秒睡眠，结束后有免疫窗口。",
    "spore": "原作必中睡眠 → 本作 2.2 秒睡眠（比其他催眠招式更长），结束后有免疫窗口。",
    "toxic": "原作剧毒逐回合加重 → 本作「剧毒」状态（重复命中叠层加重）。",
    "feather-dance": "核心暂无 -2 级攻击减益，本作施加 1 级攻击下降，可重复施放叠层。",
    "charm": "核心暂无 -2 级攻击减益，本作施加 1 级攻击下降，可重复施放叠层。",
    "follow-me": "原作吸引所有攻击 → 伙伴护卫：嘲讽 + 主战减伤。",
    "rage-powder": "原作吸引所有攻击 → 伙伴护卫：嘲讽 + 主战减伤。",
    "reflect": "原作 5 回合减半物理伤害 → 伙伴护卫减伤（本作不区分物理 / 特殊）。",
    "light-screen": "原作 5 回合减半特殊伤害 → 伙伴护卫减伤（本作不区分物理 / 特殊）。",
    "quick-guard": "原作防御先制招式 → 伙伴护卫：短时高减伤。",
    "wide-guard": "原作防御范围招式 → 伙伴护卫：短时高减伤。",
    "helping-hand": "原作提高同伴招式威力 → 为在场主战附加攻击提升。",
    "tailwind": "原作 4 回合己方速度翻倍 → 为在场主战附加速度提升。",
    "life-dew": "原作回复自己与同伴 → 伙伴技回复在场主战。",
    "aromatherapy": "原作治愈全队异常状态 → 伙伴技回复在场主战 HP（清除异常需核心另行支持）。",
    "pollen-puff": "原作对同伴使用时回复 → 伙伴技回复在场主战。",
    "heal-pulse": "原作回复目标 50% → 伙伴技回复在场主战。",
    "aqua-ring": "原作每回合回复 → 伙伴技小幅回复主战并附加持续回复。",
    "pay-day": "原作战后得钱不实现。",
    "pluck": "原作吃掉树果不实现。",
    "bug-bite": "原作吃掉树果不实现；作为绝招使用时威力按本作绝招标准折算。",
    "u-turn": "原作攻击后换人 → 伙伴突进，换人不实现。",
    "circle-throw": "原作强制换下对手不实现；先制 -6 → 前摇较长。",
    "smack-down": "原作击落飞行宝可梦不实现。",
    "hex": "原作对异常状态目标威力翻倍 → 条件加成未实现，取基础威力。",
    "venoshock": "原作对中毒目标威力翻倍 → 条件加成未实现，取等效威力。",
    "echoed-voice": "原作连续使用威力递增 → 未实现，取等效威力。",
    "rollout": "原作连续 5 回合威力递增 → 伙伴单次突进，取等效威力。",
    "rage-fist": "原作被攻击次数越多威力越高 → 未实现，取等效威力。",
    "super-fang": "原作使目标 HP 减半 → 本作取固定等效威力。",
    "night-shade": "原作按等级造成固定伤害 → 本作取等效威力。",
    "psyshock": "原作以对手物理防御计算 → 本作只有单一攻击 / 防御轴，无区别。",
    "electro-ball": "原作威力随速度差变化 → 本作取等效威力，弹速更快。",
    "grass-knot": "原作威力随目标体重变化 → 本作取等效威力。",
    "low-kick": "原作威力随目标体重变化 → 本作取等效威力。",
    "heavy-slam": "原作威力随体重比变化 → 本作取等效威力。",
    "charge-beam": "原作 70% 提高自身特攻未实现。",
    "focus-energy": "原作提高 2 级击中要害率 → 本作「暴击率提升」（crit_up_2，暴击阶段 +2）。",
    "fake-out": "原作仅出场首回合可用并使对手畏缩 → 前摇极短、CD 较长；畏缩不实现。",
    "revenge": "原作受击后威力翻倍、先制 -4 → 伙伴突进，条件加成未实现。",
    "sucker-punch": "原作需对手正要攻击才成功 → 伙伴突进，条件不实现。",
    "petal-dance": "原作连续乱舞后混乱 → 本作单次范围绝招，自身混乱不实现。",
    "thrash": "原作连续乱打后混乱 → 本作单次范围绝招，自身混乱不实现。",
    "metal-claw": "原作 10% 提高自身攻击未实现。",
    "rapid-spin": "原作解除束缚 / 撒菱与提速未实现。",
    "flame-charge": "原作提高自身速度未实现。",
    "quiver-dance": "原作提高特攻 / 特防 / 速度 → 本作单一攻击轴，映射为攻击提升。",
    "calm-mind": "原作提高特攻 / 特防 → 本作单一攻击轴，映射为攻击提升。",
    "nasty-plot": "原作大幅提高特攻 → 本作单一攻击轴，映射为攻击大幅提升。",
    "bulk-up": "原作提高攻击与防御 → 本作只附加攻击提升。",
    "howl": "原作同时提高同伴攻击 → 本作只作用于自身。",
    "acid-spray": "原作大幅降低特防 → 本作单一防御轴，映射为不叠层的被标记（受伤增加），避免齐射多枚叠加过强。",
    "struggle-bug": "原作降低特攻 → 本作映射为攻击下降。",
    "eerie-impulse": "原作大幅降低特攻 → 本作单一攻击轴，映射为攻击下降；核心暂无 -2 级减益，施加 1 级，可重复施放叠层。",
    "mud-slap": "原作降低命中率 → 本作没有命中判定，映射为短暂减速。",
    "crush-claw": "原作 50% 降低防御 → 命中必定附加短时防御下降。",
    "razor-shell": "原作 50% 降低防御 → 命中必定附加短时防御下降。",
    "moonblast": "原作 30% 降低特攻 → 命中附加短时攻击下降。",
    "vital-throw": "原作后攻但必中 → 前摇较长、无散射。",
    "smart-strike": "原作必中 → 无额外前摇惩罚。",
    "aerial-ace": "原作必中 → 伙伴突进不受命中影响。",
    "disarming-voice": "原作必中 → 无散射。",
    "glare": "原作必定麻痹 → 2.5 秒麻痹，结束后有免疫窗口。",
    "thunder-wave": "原作必定麻痹 → 2.5 秒麻痹，结束后有免疫窗口。",
    "stun-spore": "原作必定麻痹 → 2.5 秒麻痹，结束后有免疫窗口。",
    "zap-cannon": "原作命中必定麻痹 → 命中附加 2 秒麻痹；命中率 50% → 很长的前摇预警。",
    "inferno": "原作命中必定灼伤 → 命中附加灼伤；命中率 50% → 很长的前摇预警。",
    "string-shot": "原作大幅降低速度 → 速度下降（较长持续时间）。",
    "icy-wind": "原作必定降低速度 → 命中附加速度下降。",
    "electroweb": "原作必定降低速度 → 每枚命中附加减速。",
    "mud-shot": "原作必定降低速度 → 每枚命中附加减速。",
    "tri-attack": "原作三种光线 20% 附加异常 → 三枚扇形投射物，附加异常不实现。",
}


def pp_factor(pp):
    if pp is None:
        return 1.0
    if pp >= 30:
        return 0.95
    if pp >= 20:
        return 1.0
    if pp >= 15:
        return 1.05
    if pp >= 10:
        return 1.12
    return 1.25


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def r2(v):
    return round(v + 1e-9, 2)


def game_of_form(form):
    return derived[form]["game"]


def learn_method(form, api):
    e = derived[form]["moves"].get(api)
    return e  # [method, level] or None


# --- Read canon data
canon_raw = {}
for api in MOVES:
    canon_raw[api] = json.load(open(os.path.join(cache_root, "move", api + ".json"), encoding="utf-8"))


def mid(api):
    return "canon_" + api.replace("-", "_")


# --- Validate move sets
usage = {}  # api -> set(family)
learnsets = {}
errors = []
batch_of_family = {fam: (1 if fam in BATCH1 else 2) for fam in FAMILIES}
all_family_ids = set(roster["creatures"].keys()) | {"pikachu", "squirtle", "charmander", "bulbasaur"}
if set(FAMILIES) != all_family_ids:
    errors.append("family set mismatch: missing %s extra %s" % (all_family_ids - set(FAMILIES), set(FAMILIES) - all_family_ids))

for fam, stages in FAMILIES.items():
    fam_forms = [f for f in roster["forms"] if f["family_id"] == fam]
    fam_forms.sort(key=lambda f: f["stage"])
    if [f["id"] for f in fam_forms] != [s[0] for s in stages]:
        errors.append("%s stage forms mismatch %s" % (fam, [f["id"] for f in fam_forms]))
    learnsets[fam] = {}
    prev_sig = None
    for idx, (form, small, sig, partner) in enumerate(stages):
        stage = idx + 1
        methods = {}
        for api, slot in [(small[0], "small"), (small[1], "small"), (sig, "signature"), (partner, "partner")]:
            if api not in MOVES:
                errors.append("%s: unknown move %s" % (form, api))
                continue
            code = MOVES[api][0]
            if slot == "small" and code not in SMALL_OK:
                errors.append("%s: %s (%s) not allowed as small" % (form, api, code))
            if slot == "signature" and code != "SIG":
                errors.append("%s: %s not signature" % (form, api))
            if slot == "partner" and code not in PARTNER_OK:
                errors.append("%s: %s (%s) not allowed as partner" % (form, api, code))
            lm = learn_method(form, api)
            if lm is not None:
                ent = {"method": lm[0]}
                if lm[0] == "level-up":
                    ent["level"] = lm[1]
                methods[mid(api)] = ent
            else:
                # Inherited: an earlier stage of the family learned it, and evolved forms keep their
                # moves
                found = None
                for prev_form, *_ in stages[:idx]:
                    plm = learn_method(prev_form, api)
                    if plm is not None:
                        found = (prev_form, plm)
                        break
                if found is None:
                    errors.append("ILLEGAL %s cannot learn %s" % (form, api))
                    continue
                ent = {"method": "pre-evolution", "from_form": found[0], "from_method": found[1][0]}
                if found[1][0] == "level-up":
                    ent["level"] = found[1][1]
                methods[mid(api)] = ent
            usage.setdefault(api, set()).add(fam)
        kinds = [MOVES[a][0] for a in small if a in MOVES]
        if small[0] == small[1]:
            errors.append("%s duplicate small" % form)
        dmg = [k for k in kinds if k in ("P", "M")]
        if not dmg:
            errors.append("%s has no damaging small move" % form)
        if kinds.count("P") > 1 or kinds.count("M") > 1:
            errors.append("%s has two small moves of the same attack kind (AI only uses one)" % form)
        if idx > 0:
            p = stages[idx - 1]
            if sorted(p[1]) == sorted(small) and p[2] == sig and p[3] == partner:
                errors.append("%s evolution changes nothing" % form)
        learnsets[fam][str(stage)] = {
            "form": form,
            "moves": [mid(a) for a in small],
            "signature": mid(sig),
            "partner_skill": mid(partner),
            "batch": batch_of_family[fam],
            "source": {
                "game": game_of_form(form),
                "api": "https://pokeapi.co/api/v2/pokemon/%s" % form,
                "methods": methods,
            },
        }

unused = set(MOVES) - set(usage)
if BATCH1_MOVES - set(MOVES) or len(BATCH1_MOVES) > 30:
    errors.append("bad batch1 list")
for fam in BATCH1:
    used = {a for st in FAMILIES[fam] for a in st[1] + [st[2], st[3]]}
    if not used & BATCH1_MOVES:
        errors.append("batch1 family %s has no batch1 move" % fam)
if unused:
    errors.append("unused moves in spec: %s" % sorted(unused))

if errors:
    print("\n".join(errors))
    sys.exit(1)


# --- Game parameters
def build_move(api):
    code, sum_en, sum_zh, ov = MOVES[api]
    raw = canon_raw[api]
    names = {n["language"]["name"]: n["name"] for n in raw["names"]}
    mtype = raw["type"]["name"]
    power, acc, pp, prio = raw["power"], raw["accuracy"], raw["pp"], raw["priority"]
    eff = EFF.get(api, power if power else 60)
    ppf = pp_factor(pp)
    kind = KIND[code]
    notes = []
    m = {"display_name": names["en"].upper(), "type": mtype, "kind": kind}
    status = ov.get("status", "")
    if code == "M":
        m["power"] = int(clamp(round(11 + eff * 0.08), 12, 22))
        m["range"] = ov.get("range", 48)
        if prio > 0:
            wu = {1: 0.16, 2: 0.12}.get(prio, 0.1)
        elif prio < 0:
            wu = 0.34 + min(0.3, 0.06 * -prio)
        else:
            wu = 0.34
        if acc is not None and acc < 100:
            wu += (100 - acc) * 0.005
        m["windup"] = r2(ov.get("windup", wu))
        m["cooldown"] = r2(ov.get("cooldown", clamp((0.85 + eff / 150.0) * ppf, 0.9, 2.6)))
    elif code == "P":
        m["power"] = int(clamp(round(7 + eff * 0.08), 9, 19))
        m["range"] = ov.get("range", 210)
        m["windup"] = r2(ov.get("windup", 0.2 if prio > 0 else 0.42))
        m["cooldown"] = r2(ov.get("cooldown", clamp((1.4 + eff / 100.0) * ppf, 1.4, 3.2)))
        m["projectile_speed"] = ov.get("projectile_speed", TYPE_SPEED[mtype])
        m["spread_deg"] = round((100 - acc) * 0.6, 1) if acc is not None else 0.0
    elif code == "SIG":
        m["power"] = int(clamp(round(32 + eff * 0.13), 42, 56))
        wu = 1.0 + ((100 - acc) * 0.01 if acc is not None else 0.0) + (0.15 if eff >= 130 else 0.0)
        m["windup"] = r2(ov.get("windup", clamp(wu, 1.0, 1.6)))
        m["shape"] = ov.get("shape", "circle")
        m["range"] = ov.get("range", 260)
        if m["shape"] == "circle":
            m["radius"] = ov.get("radius", 76)
        else:
            m["width"] = ov.get("width", 60)
        m["cooldown"] = 0.0
    elif code == "S":
        st = ov["status_target"]
        if st == "enemy":
            m["range"] = int(round(210 - (100 - acc) * 1.0)) if acc is not None else 210
            m["target"] = "enemy"
        elif st == "ally":
            m["range"] = 260
            m["target"] = "ally"
        else:
            m["range"] = 0
            m["target"] = "self"
        m["status_target"] = st
        wu = 0.2 if prio > 0 else 0.4 + ((100 - acc) * 0.008 if acc is not None else 0.0)
        m["windup"] = r2(ov.get("windup", wu))
        base = 9.0 if pp >= 30 else 10.0 if pp >= 20 else 11.0 if pp >= 15 else 12.0 if pp >= 10 else 14.0
        if status in ("sleep", "paralysis"):
            base += 2.0
        m["cooldown"] = ov.get("cooldown", base)
    elif code == "H":
        m["target"] = "self"
        m["status_target"] = "self"
        m["heal_pct"] = 0.14 if api in ("recover", "slack-off", "roost") else 0.12
        m["range"] = 0
        m["windup"] = 0.5
        m["cooldown"] = 13.0 if pp <= 5 else 12.0
    elif code == "PR":
        m["target"] = "self"
        m["status_target"] = "self"
        status = "protect"
        m["range"] = 0
        m["windup"] = 0.1
        m["cooldown"] = 9.0
        m["duration"] = 1.2
    elif code == "F":
        m["terrain"] = ov["terrain"]
        m["range"] = 0
        m["windup"] = 0.6
        m["cooldown"] = 20.0
    elif code == "D":
        m["power"] = int(clamp(round(18 + eff * 0.08), 20, 30))
        m["range"] = 220
        ds = 420 + (60 if prio > 0 else 0) - (40 if eff >= 110 else 0)
        m["dash_speed"] = ds
        m["windup"] = r2(ov.get("windup", 0.2 if prio > 0 else 0.3))
        m["cooldown"] = 0.0
    elif code == "V":
        m["count"] = ov["count"]
        m["spread_deg"] = ov["spread_deg"]
        m["power"] = int(clamp(round(7 + (power or 40) * 0.08), 8, 13))
        m["range"] = 230
        m["windup"] = 0.4
        m["cooldown"] = 0.0
        m["projectile_speed"] = TYPE_SPEED[mtype]
    elif code == "G":
        m["shield_reduction"] = ov["shield_reduction"]
        m["duration"] = ov["duration"]
        m["range"] = 0
        m["windup"] = 0.15 if prio > 0 else 0.3
        m["cooldown"] = 0.0
    elif code == "PH":
        m["target"] = "active_ally"
        m["status_target"] = "ally"
        m["heal_pct"] = ov["heal_pct"]
        m["range"] = 260
        m["windup"] = 0.5
        # A partner skill ignores cooldown, but in a normal slot healing needs one or it could be
        # spammed
        m["cooldown"] = ov.get("cooldown", 0.0)
    if status:
        m["status"] = status
        if "duration" not in m:
            m["duration"] = ov.get("duration", 0.0)
        if "status_target" not in m:
            m["status_target"] = "enemy" if code in ("M", "P", "SIG", "D", "V") else "self"
    if ov.get("crit_stage"):
        m["crit_stage"] = ov["crit_stage"]
    if ov.get("status_chance") is not None:
        m["status_chance"] = ov["status_chance"]
    # Visuals and sound
    m["vfx_profile"] = api.replace("-", "_")
    if code in ("P", "V", "SIG"):
        m["vfx"] = TEX + TYPE_TEX[mtype]
    elif code in ("M", "D"):
        m["vfx"] = TEX + MELEE_TEX.get(mtype, "particles/slash_02.png")
    elif code in ("PR", "G"):
        m["vfx"] = TEX + "spells/pixelart_shield.png"
    elif code == "F":
        m["vfx"] = TEX + "particles/magic_03.png"
    elif code in ("H", "PH"):
        m["vfx"] = TEX + "particles/magic_02.png"
    else:
        m["vfx"] = TEX + ("particles/magic_04.png" if m.get("status_target") != "enemy" else "particles/magic_05.png")
    if code in ("H", "PH"):
        m["sfx"] = "heal"
    elif code in ("PR", "G"):
        m["sfx"] = "shield"
    elif code == "F":
        m["sfx"] = "resource_gain"
    elif code == "S":
        m["sfx"] = "hit_light" if m["status_target"] == "enemy" else "resource_gain"
    elif code in ("SIG", "D"):
        m["sfx"] = "hit_heavy"
    elif code == "M":
        m["sfx"] = "hit_heavy" if m["power"] >= 18 else "hit_light"
    else:
        m["sfx"] = "hit_light"
    # Mapping notes
    if power is not None or api in EFF:
        if "power" in m:
            if api in EFF:
                notes.append("原作威力 %s，按等效威力 %d 折算 → 本作威力 %d。" % (power if power is not None else "可变", eff, m["power"]))
            else:
                notes.append("原作威力 %d → 本作威力 %d（单一攻击 / 防御轴）。" % (power, m["power"]))
    if prio:
        notes.append("先制 %+d → 前摇 %.2f 秒。" % (prio, m["windup"]))
    if acc is None:
        if code in ("P", "M", "SIG", "D", "V"):
            notes.append("原作必中 → 无散射 / 无命中惩罚。")
    elif acc < 100:
        if code == "P":
            notes.append("命中 %d%% → 散射 %.1f 度（按实际碰撞判定，无隐藏的命中判定）。" % (acc, m["spread_deg"]))
        elif code in ("M", "SIG", "S"):
            notes.append("命中 %d%% → 前摇 %.2f 秒（可闪避窗口）。" % (acc, m["windup"]))
        else:
            notes.append("命中 %d%% → 以扇形散布体现。" % acc)
    if pp is not None and code in ("M", "P", "S", "H"):
        notes.append("PP %d → CD %.2f 秒。" % (pp, m["cooldown"]))
    stage_chg = [sc["change"] for sc in raw.get("stat_changes", [])]
    if code in ("S",) and stage_chg and status:
        notes.append("原作能力 %s 级 → 本作状态「%s」（%s，按核心状态定义的层数 / 倍率结算）。" % ("/".join("%+d" % c for c in stage_chg), ST_ZH[status], status))
    if m.get("crit_stage"):
        notes.append("原作容易击中要害 → 本招暴击阶级 +1。")
    chance = raw.get("effect_chance")
    if status and code in ("M", "P", "SIG", "V") and chance and chance < 100:
        notes.append("原作 %d%% 附加效果 → 本作命中必定附加短时「%s」。" % (chance, ST_ZH[status]))
    if not status and chance and chance < 30 and code in ("M", "P", "SIG"):
        notes.append("原作 %d%% 附加效果（低于 30%%）不实现。" % chance)
    if api in SPECIAL_NOTES:
        notes.append(SPECIAL_NOTES[api])
    notes.append("实时参数为本作设计映射，不等于原作数值。")
    m["notes"] = "".join(notes)
    game = "scarlet-violet" if any(game_of_form(f) == "scarlet-violet" and learn_method(f, api) for f in forms_by_id) else "brilliant-diamond-shining-pearl"
    m["canon"] = {
        "game": game,
        "api_id": api,
        "name_en": names["en"],
        "name_zh": names["zh-hans"],
        "type": mtype,
        "category": raw["damage_class"]["name"],
        "power": power,
        "accuracy": acc,
        "pp": pp,
        "priority": prio,
        "summary_en": sum_en,
        "summary_zh": sum_zh,
        "source_url": "https://pokeapi.co/api/v2/move/%s/" % api,
    }
    # Legal learners: how each form learns the move in its chosen version
    learners = {}
    for f in forms_by_id:
        lm = learn_method(f, api)
        if lm is not None:
            learners[f] = lm[0]
    m["learners"] = learners
    m["batch"] = 1 if api in BATCH1_MOVES else 2
    return m, status


def desc(m, code):
    st = m.get("status", "")
    en, zh = "", ""
    if code == "M":
        en, zh = "Close-range strike.", "近身攻击。"
        if m["windup"] <= 0.2:
            en += " Very quick wind-up."
            zh += "出手很快。"
        elif m["windup"] >= 0.45:
            en += " Slow wind-up."
            zh += "出手较慢。"
    elif code == "P":
        en, zh = "Fires a projectile.", "发射投射物。"
        if m["projectile_speed"] >= 360:
            en += " Fast projectile."
            zh += "弹速快。"
        elif m["projectile_speed"] <= 250:
            en += " Slow projectile."
            zh += "弹速慢。"
        if m["spread_deg"] > 0:
            en += " Slightly spread."
            zh += "弹道略有散射。"
        if m["windup"] <= 0.2:
            en += " Very quick wind-up."
            zh += "出手很快。"
    elif code == "SIG":
        if m["shape"] == "circle":
            en, zh = "Ultimate: blasts a target area.", "绝招：轰击目标区域。"
        else:
            en, zh = "Ultimate: strikes along a line.", "绝招：沿直线攻击。"
        if m["windup"] >= 1.4:
            en += " Long wind-up."
            zh += "预警时间较长。"
    elif code == "S":
        stk_en = ""
        stk_zh = ""
        if m["status_target"] == "self":
            return "Grants the user %s%s." % (ST_EN[st], stk_en), "使自身获得「%s」%s。" % (ST_ZH[st], stk_zh)
        if m["status_target"] == "ally":
            return "Grants the active ally %s%s." % (ST_EN[st], stk_en), "为在场的己方主战附加「%s」%s。" % (ST_ZH[st], stk_zh)
        return "Inflicts %s on a nearby foe%s." % (ST_EN[st], stk_en), "对附近一名对手施加「%s」%s。" % (ST_ZH[st], stk_zh)
    elif code == "H":
        return "Restores some of the user's HP.", "回复自身的部分 HP。"
    elif code == "PR":
        return "Raises a brief barrier that blocks all damage and new status effects.", "张开短暂的屏障，抵挡所有伤害与新的状态。"
    elif code == "F":
        t = m["terrain"]
        return "Turns the arena into a %s." % TERRAIN_EN[t], "将场地变为%s。" % TERRAIN_ZH[t]
    elif code == "D":
        en, zh = "Partner dashes into a foe.", "伙伴突进撞向对手。"
    elif code == "V":
        en, zh = "Partner fires a fan of projectiles.", "伙伴扇形齐射多枚投射物。"
    elif code == "G":
        return "Partner shields the active ally and draws enemy attacks.", "伙伴为己方主战提供减伤护盾并吸引对手火力。"
    elif code == "PH":
        en, zh = "Partner restores the active ally's HP.", "伙伴回复己方主战的 HP。"
        if st:
            en = en[:-1] + " and grants %s." % ST_EN[st]
            zh = zh[:-1] + "，并附加「%s」。" % ST_ZH[st]
        return en, zh
    if m.get("crit_stage"):
        en += " High critical-hit rate."
        zh += "容易暴击。"
    if st:
        en += " Hits inflict %s." % ST_EN[st]
        zh += "命中附加「%s」。" % ST_ZH[st]
    return en, zh


moves_out = {}
i18n_en, i18n_zh = {}, {}
statuses_used = set()
for api in sorted(MOVES):
    m, st = build_move(api)
    if st:
        statuses_used.add(st)
    m_id = mid(api)
    moves_out[m_id] = m
    d_en, d_zh = desc(m, MOVES[api][0])
    i18n_en["move." + m_id] = m["canon"]["name_en"]
    i18n_zh["move." + m_id] = m["canon"]["name_zh"]
    i18n_en["move.%s.desc" % m_id] = d_en
    i18n_zh["move.%s.desc" % m_id] = d_zh
    i18n_en["move.%s.canon" % m_id] = m["canon"]["summary_en"]
    i18n_zh["move.%s.canon" % m_id] = m["canon"]["summary_zh"]

form_games = {f: game_of_form(f) for f in sorted(forms_by_id, key=lambda x: forms_by_id[x]["dex"])}
out = {
    "schema_version": 1,
    "content_version": "2026-10-20",
    "source_policy": "原作资料取自 PokéAPI（https://pokeapi.co/api/v2/）：每个形态优先使用《朱／紫》(scarlet-violet) 版本组的可学招式（升级 / 招式机 / 蛋招式 / 教学），该作未收录的形态改用其实际登场的最近主线版本组（本批为《晶灿钻石／明亮珍珠》brilliant-diamond-shining-pearl）；进化后沿用的前一阶段招式记为 pre-evolution。canon 字段只用于展示与追溯，实时参数（威力、前摇、CD、弹速、散射、持续秒数）是本作设计映射，不等于原作数值；物理 / 特殊分类不参与伤害公式。仓库只保存派生后的精简数据，不保存 API 原始转储。",
    "form_games": form_games,
    "moves": moves_out,
    "learnsets": learnsets,
}
# learners is long, so keep it on one line to save space
for _m in moves_out.values():
    _m["learners"] = "@@L@@" + json.dumps(_m["learners"], ensure_ascii=False, separators=(",", ":"))
text = json.dumps(out, ensure_ascii=False, indent=2)
import re as _re
text = _re.sub(r'"@@L@@(.*?)"(,?)\n', lambda mo: json.loads('"' + mo.group(1) + '"') + mo.group(2) + "\n", text)
for _m in moves_out.values():
    _m["learners"] = json.loads(_m["learners"][5:])
json.loads(text)
with open(os.path.join(repo, "data/moves_canon.json"), "w", encoding="utf-8") as fh:
    fh.write(text + "\n")
with open(os.path.join(repo, "data/i18n/moves.json"), "w", encoding="utf-8") as fh:
    json.dump({"en": dict(sorted(i18n_en.items())), "zh_CN": dict(sorted(i18n_zh.items()))}, fh, ensure_ascii=False, indent=2)
    fh.write("\n")

# Write role corrections (role and preferred_range only) back to the roster
changed = False
for fam, stages in ROLE_FIXES.items():
    cr = roster["creatures"][fam]
    for stage, (role, pref) in stages.items():
        for e in cr["evolution"]["stages"]:
            if e["stage"] == stage and (e.get("role") != role or e.get("preferred_range") != pref):
                e["role"] = role
                e["preferred_range"] = pref
                changed = True
        if stage == 1 and (cr.get("role") != role or cr.get("preferred_range") != pref):
            cr["role"] = role
            cr["preferred_range"] = pref
            changed = True
if changed:
    with open(roster_path, "w", encoding="utf-8") as fh:
        json.dump(roster, fh, ensure_ascii=False, indent=2)
        fh.write("\n")

print("moves:", len(moves_out), "families:", len(learnsets))
print("statuses used:", sorted(statuses_used), "new:", sorted(statuses_used - EXISTING_STATUSES))
from collections import Counter
print("kinds:", Counter(m["kind"] for m in moves_out.values()))
print("batch1 moves:", sum(1 for m in moves_out.values() if m["batch"] == 1))
print("games:", Counter(form_games.values()))
print("move games:", Counter(m["canon"]["game"] for m in moves_out.values()))
print("roster changed:", changed)
