#!/usr/bin/env python3
# Combines a visual language per type with move archetypes into data/vfx_profiles.json; named moves
# add their own marks.
#   python3 -I tools/vfx/gen_vfx.py <out.json>
# The shipped file also has profiles added by hand, so write elsewhere and merge. Then run
# tests/view/test_view_arena.gd.
import json
import sys

OUT = sys.argv[1]

TYPES = ["normal", "fire", "water", "grass", "electric", "bug", "poison", "ground", "rock", "psychic", "ghost",
         "fairy", "fighting", "flying", "ice", "dragon", "dark", "steel"]

# Projectile look and trail per type
TYPE_TRAVEL = {
    "normal": ("orb", "line"), "fire": ("flame", "smoke"), "water": ("droplet", "bubbles"), "grass": ("leaf", "leaves"),
    "electric": ("bolt", "sparks"), "bug": ("needle", "line"), "poison": ("blob", "bubbles"), "ground": ("clod", "dust"),
    "rock": ("rock", "dust"), "psychic": ("ring", "ghost"), "ghost": ("wisp", "ghost"), "fairy": ("star", "sparkle"),
    "fighting": ("fist", "line"), "flying": ("crescent", "wind"), "ice": ("shard", "sparkle"), "dragon": ("orb", "spiral"),
    "dark": ("crescent", "ghost"), "steel": ("shard", "line"),
}


def P(p, **kw):
    d = {"p": p}
    d.update(kw)
    return d


def prof(type_, cast, travel, impact, aura=None, low=None, note=""):
    d = {"type": type_}
    if note:
        d["note"] = note
    d["cast"] = cast
    d["travel"] = travel
    d["impact"] = impact
    if aura:
        d["aura"] = aura
    if low is None:
        low = {
            "cast": [x for x in cast if x.get("key")][:1] or cast[:1],
            "impact": [x for x in impact if x.get("key")][:2] or impact[:1],
        }
    d["low"] = low
    return d


def tr(shape, trail=None, size=1.0, beam=None):
    d = {"shape": shape, "trail": trail or "line", "size": size}
    if beam:
        d["beam"] = beam
    return d


profiles = {}

# --- Default profile per type, for template moves and fallbacks
for t in TYPES:
    shape, trail = TYPE_TRAVEL[t]
    profiles[f"{t}_projectile"] = prof(t,
        [P("ring", at="caster", r0=4, r1=26, w=3, life=0.25, key=True)],
        tr(shape, trail),
        [P("elemental", at="target", key=True), P("ring", at="target", r0=6, r1=34, w=4, life=0.3)],
        note=f"{t} 默认弹道")
    profiles[f"{t}_melee"] = prof(t,
        [P("speedlines", at="caster", n=3, len=26, life=0.25, key=True)],
        tr("none", "none"),
        [P("slash", at="target", n=2, len=40, w=5, key=True), P("elemental", at="target")],
        note=f"{t} 默认近战")
    profiles[f"{t}_signature"] = prof(t,
        [P("pillar", at="caster_feet", key=True), P("converge", at="caster", n=10, r0=70, life=0.6)],
        tr(shape, trail, 1.4),
        [P("elemental", at="point", scale=2.0, key=True), P("ring", at="point", r0=20, r1=110, w=8, life=0.6, key=True), P("flash", at="point", r=60, life=0.25)],
        note=f"{t} 默认大招：保留预警与仪式感")

# Defaults for moves without damage
profiles["status_generic"] = prof("normal",
    [P("ring", at="caster_feet", r0=8, r1=50, w=4, squash=0.45, life=0.45, key=True), P("glyph", at="caster", g="arrow_up", size=14, life=0.8)],
    tr("none", "none"), [P("ring", at="target", r0=6, r1=36, w=3, life=0.35, key=True)], note="变化招式缺省")
profiles["heal_generic"] = prof("normal",
    [P("ring", at="caster_feet", r0=8, r1=44, w=3, squash=0.45, color="#7dff9a", life=0.5, key=True)],
    tr("none", "none"), [P("plus", at="target", n=6, color="#7dff9a", key=True), P("ring", at="target", r0=6, r1=40, w=3, color="#7dff9a", life=0.5)],
    aura={"id": "regen"}, note="治疗缺省")
profiles["field_generic"] = prof("normal",
    [P("ring", at="caster_feet", r0=10, r1=70, w=5, squash=0.45, life=0.6, key=True)],
    tr("none", "none"), [P("ring", at="point", r0=10, r1=60, w=3, life=0.5, key=True)], note="场地缺省（地形波纹由 terrain_changed 负责）")
profiles["default"] = prof("normal",
    [P("ring", at="caster", r0=4, r1=24, w=3, life=0.25, key=True)],
    tr("orb", "line"), [P("ring", at="target", r0=6, r1=32, w=4, life=0.3, key=True), P("sparks", at="target", n=8, reach=30)],
    note="最终兜底")

# --- Reference moves: Agility, Swords Dance, Focus Energy, Thunder Wave, Thunderbolt, Protect, Recover
profiles["agility"] = prof("psychic",
    [P("speedlines", at="caster", n=6, len=46, life=0.45, key=True), P("afterimage", at="caster", n=3, life=0.5, key=True),
     P("glyph", at="caster", g="chevrons", size=16, color="#7fe9ff", life=0.9)],
    tr("none", "none"),
    [P("ring", at="caster_feet", r0=10, r1=48, w=3, squash=0.45, color="#7fe9ff", life=0.35)],
    aura={"id": "afterimage", "color": "#7fe9ff"},
    low={"cast": [P("speedlines", at="caster", n=3, len=40, life=0.4)], "impact": []},
    note="高速移动：速度残影 + 上冲双箭头；持续残影")
profiles["swords_dance"] = prof("normal",
    [P("orbit", at="caster", n=4, r=34, shape="blade", spin=7.0, life=1.0, key=True), P("glyph", at="caster", g="sword", size=18, color="#ff6b5e", life=1.0, key=True)],
    tr("none", "none"),
    [P("starburst", at="caster", n=6, r=30, color="#ff6b5e", life=0.35)],
    aura={"id": "blades", "color": "#ff8a7a"},
    low={"cast": [P("orbit", at="caster", n=2, r=32, shape="blade", spin=7.0, life=0.8)], "impact": []},
    note="剑舞：环绕剑影 + 攻击强化标记")
profiles["focus_energy"] = prof("normal",
    [P("converge", at="caster", n=14, r0=80, color="#ffcf5a", life=0.7, key=True), P("flash", at="caster", r=26, color="#fff2b0", life=0.3, delay=0.55),
     P("glyph", at="caster", g="crit", size=16, color="#ffcf5a", life=1.0)],
    tr("none", "none"),
    [P("ring", at="caster", r0=30, r1=8, w=3, color="#ffcf5a", life=0.4)],
    aura={"id": "focus", "color": "#ffcf5a"},
    low={"cast": [P("converge", at="caster", n=6, r0=60, color="#ffcf5a", life=0.6)], "impact": []},
    note="聚气：向内聚焦光线 + 暴击标记；持续聚焦光晕（暴击时另有暴击反馈）")
profiles["thunder_wave"] = prof("electric",
    [P("arcs", at="caster", n=3, spread=70, len=60, life=0.45, key=True)],
    tr("none", "none", beam=[P("arcs", from_="caster", at="target", n=4, spread=55, life=0.55, key=True)]),
    [P("lattice", at="target", r=30, life=0.7, key=True), P("ring", at="target_feet", r0=12, r1=40, w=3, squash=0.45, life=0.4)],
    aura={"id": "static"},
    note="电磁波：同心弧形电波推向目标，命中后菱形电网（麻痹），与十万伏特的折线雷击轮廓不同")
profiles["thunderbolt"] = prof("electric",
    [P("sparks", at="caster", n=10, reach=36, life=0.35, key=True), P("converge", at="caster", n=8, r0=50, life=0.4)],
    tr("bolt", "sparks", 1.3, beam=[P("bolt", from_="caster", at="target", w=6, branches=3, life=0.35, key=True)]),
    [P("bolt", from_="sky", at="point", n=3, w=6, life=0.45, key=True), P("flash", at="point", r=46, life=0.2), P("ring", at="point", r0=10, r1=70, w=5, life=0.45)],
    note="十万伏特：折线雷击（自天而降 / 施放者到目标）+ 闪光")
profiles["protect"] = prof("normal",
    [P("barrier", at="caster", r=40, life=0.6, color="#9fe6ff", key=True), P("ring", at="caster_feet", r0=46, r1=30, w=4, squash=0.45, color="#9fe6ff", life=0.35)],
    tr("none", "none"),
    [P("barrier", at="caster", r=42, life=0.35, color="#ffffff")],
    aura={"id": "barrier", "color": "#9fe6ff"},
    note="守住：可见六角屏障；持续期间常驻屏障，受击时涟漪")
profiles["recover"] = prof("normal",
    [P("converge", at="caster", n=10, r0=56, color="#7dff9a", life=0.5, key=True), P("ring", at="caster_feet", r0=8, r1=46, w=3, squash=0.45, color="#7dff9a", life=0.55)],
    tr("none", "none"),
    [P("plus", at="caster", n=8, color="#7dff9a", key=True), P("pillar", at="caster_feet", color="#7dff9a", life=0.7)],
    aura={"id": "regen"},
    note="自我再生：绿光内聚 + 十字上升 + 治疗光柱")

# --- Moves of the four starters in battle_config.json
profiles["tackle"] = prof("normal",
    [P("speedlines", at="caster", n=3, len=30, life=0.25, key=True)], tr("none", "none"),
    [P("starburst", at="target", n=5, r=26, key=True), P("ring", at="target", r0=6, r1=30, w=4, life=0.25)], note="撞击：冲撞星形")
profiles["scratch"] = prof("normal",
    [P("ring", at="caster", r0=4, r1=18, w=2, life=0.2, key=True)], tr("none", "none"),
    [P("slash", at="target", n=3, len=34, w=3, angle=-50, key=True)], note="抓：三道爪痕")
profiles["quick_attack"] = prof("normal",
    [P("afterimage", at="caster", n=2, life=0.3, key=True), P("speedlines", at="caster", n=5, len=40, life=0.3)], tr("none", "none"),
    [P("flash", at="target", r=24, life=0.15, key=True), P("slash", at="target", n=1, len=46, w=4)], note="电光一闪：残影 + 白闪")
profiles["slash"] = prof("normal",
    [P("glyph", at="caster", g="sword", size=12, life=0.4, key=True)], tr("none", "none"),
    [P("slash", at="target", n=1, len=64, w=7, angle=-35, key=True), P("sparks", at="target", n=6, reach=28)], note="劈开：一道长斩")
profiles["thunder_shock"] = prof("electric",
    [P("sparks", at="caster", n=6, reach=24, life=0.25, key=True)], tr("bolt", "sparks"),
    [P("elemental", at="target", key=True), P("sparks", at="target", n=8, reach=26)], note="电击：短折线电弹")
profiles["water_gun"] = prof("water",
    [P("ring", at="caster", r0=4, r1=22, w=3, life=0.25, key=True)], tr("droplet", "bubbles"),
    [P("elemental", at="target", key=True), P("debris", at="target", n=6, style="drops"), P("ring", at="target_feet", r0=8, r1=36, w=3, squash=0.45, life=0.35)], note="水枪：水滴 + 溅水 + 地面涟漪")
profiles["ember"] = prof("fire",
    [P("sparks", at="caster", n=5, reach=20, color="#ffb35e", life=0.25, key=True)], tr("flame", "smoke"),
    [P("elemental", at="target", key=True), P("sparks", at="target", n=6, reach=24, color="#ffb35e")], note="火花：小火团")
profiles["razor_leaf"] = prof("grass",
    [P("orbit", at="caster", n=3, r=22, shape="leaf", spin=9.0, life=0.35, key=True)], tr("leaf", "leaves"),
    [P("slash", at="target", n=2, len=30, w=3, key=True), P("elemental", at="target")], note="飞叶快刀：旋叶 + 割痕")
profiles["hydro_pump"] = prof("water",
    [P("converge", at="caster", n=8, r0=60, life=0.6, key=True), P("ring", at="caster_feet", r0=10, r1=50, w=4, squash=0.45)], tr("droplet", "bubbles", 1.4),
    [P("debris", at="point", n=10, style="drops", key=True), P("ring", at="point", r0=20, r1=100, w=6, squash=0.6, life=0.6, key=True)], note="水炮：直线水柱 + 水花")
profiles["hydro_cannon"] = prof("water",
    [P("pillar", at="caster_feet", key=True), P("converge", at="caster", n=12, r0=80, life=0.7)], tr("droplet", "bubbles", 1.6),
    [P("debris", at="point", n=14, style="drops", key=True), P("ring", at="point", r0=20, r1=120, w=8, squash=0.6, life=0.7, key=True), P("flash", at="point", r=60, life=0.2)], note="加农水炮：光柱蓄力 + 大水花")
profiles["flamethrower"] = prof("fire",
    [P("sparks", at="caster", n=10, reach=40, color="#ffb35e", life=0.4, key=True), P("ring", at="caster", r0=6, r1=40, w=4)], tr("flame", "smoke", 1.4),
    [P("elemental", at="point", scale=1.8, key=True), P("sparks", at="point", n=12, reach=60, color="#ffb35e", key=True)], note="喷射火焰：直线火舌")
profiles["blast_burn"] = prof("fire",
    [P("pillar", at="caster_feet", key=True), P("cracks", at="caster_feet", n=5, len=40, color="#ff8a3d")], tr("flame", "smoke", 1.6),
    [P("cracks", at="point", n=8, len=80, color="#ff8a3d", key=True), P("elemental", at="point", scale=2.4, key=True), P("flash", at="point", r=80, life=0.25)], note="爆炸烈焰：地裂火")
profiles["solar_beam"] = prof("grass",
    [P("converge", at="caster", n=14, r0=90, color="#f8ffb0", life=0.8, key=True), P("flash", at="caster", r=30, color="#f8ffb0", life=0.25, delay=0.6)], tr("leaf", "leaves", 1.4),
    [P("flash", at="point", r=70, color="#f8ffb0", life=0.3, key=True), P("ring", at="point", r0=20, r1=90, w=6, life=0.55)], note="日光束：吸光蓄力 + 白光")
profiles["frenzy_plant"] = prof("grass",
    [P("pillar", at="caster_feet", key=True)], tr("leaf", "leaves", 1.6),
    [P("spiral", at="point", r=80, turns=1.5, n=4, key=True), P("cracks", at="point", n=6, len=70, color="#6cd36c", key=True), P("elemental", at="point", scale=2.2)], note="疯狂植物：藤蔓螺旋破土")
profiles["aqua_tail"] = prof("water",
    [P("spiral", at="caster", r=26, turns=1.0, n=2, life=0.35, key=True)], tr("none", "none"),
    [P("slash", at="target", n=1, len=56, w=8, angle=20, key=True), P("debris", at="target", n=8, style="drops")], note="水流尾：水旋 + 横扫")
profiles["synthesis"] = prof("grass",
    [P("converge", at="caster", n=12, r0=70, color="#f8ffb0", life=0.6, key=True)], tr("none", "none"),
    [P("plus", at="target", n=6, color="#7dff9a", key=True), P("orbit", at="caster", n=4, r=26, shape="leaf", spin=3.0, life=0.8)], aura={"id": "regen"}, note="光合作用：日光内聚 + 叶片环绕")
profiles["grassy_terrain"] = prof("grass",
    [P("ring", at="caster_feet", r0=10, r1=90, w=5, squash=0.45, life=0.7, key=True), P("orbit", at="caster", n=5, r=40, shape="leaf", spin=2.0, life=0.8)], tr("none", "none"),
    [P("ring", at="point", r0=10, r1=60, w=3, life=0.5, key=True)], note="青草场地：叶环扩散")
profiles["thunder_volley"] = prof("electric",
    [P("fan", at="caster", n=5, spread=40, len=70, life=0.35, key=True), P("sparks", at="caster", n=8, reach=30)], tr("bolt", "sparks"),
    [P("elemental", at="target", key=True), P("glyph", at="target", g="mark", size=12, life=0.6)], note="雷电齐射：扇形 + 标记")
profiles["spark_volley"] = prof("electric",
    [P("fan", at="caster", n=3, spread=26, len=56, life=0.3, key=True)], tr("orb", "sparks"),
    [P("sparks", at="target", n=10, reach=30, key=True), P("glyph", at="target", g="mark", size=10, life=0.5)], note="火花齐射：圆形电球")
profiles["flame_dash"] = prof("fire",
    [P("afterimage", at="caster", n=2, life=0.35, key=True), P("sparks", at="caster", n=6, reach=26, color="#ffb35e")], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.4, key=True)]),
    [P("elemental", at="target", key=True), P("ring", at="target", r0=8, r1=44, w=5)], note="火焰冲刺：火尾拖迹")
profiles["blaze_dash"] = prof("fire",
    [P("afterimage", at="caster", n=3, life=0.4, key=True), P("pillar", at="caster_feet", life=0.5)], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.45, key=True)]),
    [P("cracks", at="target_feet", n=5, len=36, color="#ff8a3d", key=True), P("elemental", at="target", scale=1.4)], note="烈焰冲刺：落地地裂")
profiles["shell_guard"] = prof("water",
    [P("dome", at="caster", r=40, life=0.6, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.3)]),
    [P("dome", at="target", r=44, life=0.8, key=True), P("ring", at="caster_feet", r0=10, r1=56, w=4, squash=0.45, color="#ffd23f")], note="甲壳守护：六边形罩 + 嘲讽环")
profiles["fortress_guard"] = prof("water",
    [P("dome", at="caster", r=46, life=0.7, key=True), P("glyph", at="caster", g="shield", size=16, life=0.8)], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.3)]),
    [P("dome", at="target", r=50, life=0.9, key=True), P("starburst", at="target", n=6, r=36, color="#8fe3ff")], note="堡垒守护：双层罩 + 盾徽")
profiles["heal_pulse"] = prof("grass",
    [P("ring", at="caster", r0=6, r1=40, w=3, color="#7dff9a", life=0.4, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#7dff9a", life=0.35, key=True)]),
    [P("plus", at="target", n=8, color="#7dff9a", key=True), P("ring", at="target_feet", r0=8, r1=50, w=4, squash=0.45, color="#7dff9a")], note="治愈波动：绿色光束 + 十字")
profiles["heal_pulse_plus"] = prof("grass",
    [P("converge", at="caster", n=8, r0=50, color="#7dff9a", life=0.45, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#7dff9a", life=0.4, key=True)]),
    [P("plus", at="target", n=10, color="#7dff9a", key=True), P("pillar", at="target_feet", color="#7dff9a", life=0.6)], aura={"id": "regen"}, note="强化治愈：光柱 + 持续回复")
profiles["aromatherapy"] = prof("grass",
    [P("spiral", at="caster", r=34, turns=1.2, n=3, color="#ffc8e8", life=0.6, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#ffc8e8", life=0.35)]),
    [P("starburst", at="target", n=8, r=30, color="#ffc8e8", key=True), P("plus", at="target", n=5, color="#7dff9a")], note="芳香治疗：花香螺旋")

# Support moves from the roster templates
profiles["roster_recover"] = dict(profiles["recover"], note="roster 模板的自我再生，与 recover 同表现", alias_of="recover")
profiles["roster_harden"] = prof("normal",
    [P("glyph", at="caster", g="shield", size=16, color="#4fa3ff", life=0.8, key=True), P("ring", at="caster", r0=40, r1=24, w=4, color="#4fa3ff", life=0.35)], tr("none", "none"),
    [P("starburst", at="caster", n=4, r=26, color="#b8c4cc")], aura={"id": "guard_up"}, note="变硬：盾徽收缩 + 金属闪光")
profiles["roster_volley"] = prof("normal",
    [P("fan", at="caster", n=3, spread=30, len=60, life=0.35, key=True)], tr("orb", "line"), [P("ring", at="target", r0=6, r1=30, w=4, key=True)], note="模板齐射")
profiles["roster_dash"] = prof("normal",
    [P("afterimage", at="caster", n=2, life=0.35, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.4, key=True)]),
    [P("starburst", at="target", n=5, r=28, key=True)], note="模板冲刺")
profiles["roster_guard"] = prof("normal",
    [P("dome", at="caster", r=40, life=0.6, key=True)], tr("none", "none"), [P("dome", at="target", r=44, life=0.8, key=True)], note="模板守护")
profiles["roster_heal"] = prof("normal",
    [P("ring", at="caster", r0=6, r1=40, w=3, color="#7dff9a", life=0.4, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#7dff9a", life=0.35)]),
    [P("plus", at="target", n=8, color="#7dff9a", key=True)], note="模板治疗")

# --- Common canon moves; each needs a distinct silhouette within its type
def atk(type_, cast, travel, impact, note, aura=None):
    return prof(type_, cast, travel, impact, aura=aura, note=note)

canon = {
    # Normal
    "body_slam": atk("normal", [P("speedlines", at="caster", n=4, len=34, key=True)], tr("none", "none"), [P("cracks", at="target_feet", n=4, len=30, color="#efe6d2", key=True), P("starburst", at="target", n=6, r=30)], "泰山压顶：落地裂纹 + 麻痹几率", aura={"id": "static"}),
    "hyper_beam": atk("normal", [P("converge", at="caster", n=16, r0=90, life=0.8, key=True), P("pillar", at="caster_feet")], tr("ring", "line", 1.6), [P("flash", at="point", r=90, life=0.3, key=True), P("ring", at="point", r0=20, r1=130, w=10, life=0.7, key=True)], "破坏光线"),
    "headbutt": atk("normal", [P("glyph", at="caster", g="fist", size=12, key=True)], tr("none", "none"), [P("starburst", at="target", n=4, r=24, key=True), P("stars", at="target", n=3, r=18, life=0.6)], "头锤：星星绕头（畏缩）"),
    "double_edge": atk("normal", [P("afterimage", at="caster", n=3, key=True)], tr("none", "none"), [P("starburst", at="target", n=8, r=34, key=True), P("starburst", at="caster", n=4, r=18)], "舍身冲撞：双向冲击"),
    "harden": dict(profiles["roster_harden"], alias_of="roster_harden"),
    "defense_curl": atk("normal", [P("spiral", at="caster", r=24, turns=1.0, n=1, color="#4fa3ff", key=True)], tr("none", "none"), [P("ring", at="caster", r0=30, r1=18, w=4, color="#4fa3ff")], "变圆：内卷螺旋", aura={"id": "guard_up"}),
    "growl": atk("normal", [P("arcs", at="caster", n=3, spread=90, len=50, color="#efe6d2", key=True)], tr("none", "none"), [P("glyph", at="target", g="arrow_down", size=14, color="#ff8a7a", key=True)], "叫声：声波 + 攻击下降"),
    # Fire
    "fire_blast": atk("fire", [P("pillar", at="caster_feet", key=True)], tr("flame", "smoke", 1.5), [P("starburst", at="point", n=5, r=70, color="#ff8a3d", key=True), P("elemental", at="point", scale=2.0)], "大字爆炎：五芒火字"),
    "fire_spin": atk("fire", [P("spiral", at="caster", r=26, turns=1.0, n=2, color="#ff8a3d", key=True)], tr("flame", "smoke"), [P("spiral", at="target", r=34, turns=2.0, n=3, color="#ff8a3d", key=True)], "火焰旋涡：火环困住", aura={"id": "flames"}),
    "flame_wheel": atk("fire", [P("orbit", at="caster", n=6, r=26, shape="orb", spin=10.0, color="#ff8a3d", life=0.4, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.35, key=True)]), [P("ring", at="target", r0=10, r1=40, w=6, color="#ff8a3d", key=True)], "火焰轮：火轮冲撞"),
    "will_o_wisp": atk("fire", [P("orbit", at="caster", n=3, r=30, shape="orb", spin=2.0, color="#8ad0ff", life=0.6, key=True)], tr("wisp", "ghost"), [P("glyph", at="target", g="flame", size=14, color="#ff8a3d", key=True)], "鬼火：蓝色火球", aura={"id": "flames"}),
    "heat_wave": atk("fire", [P("arcs", at="caster", n=4, spread=80, len=70, color="#ff8a3d", key=True)], tr("none", "none"), [P("elemental", at="target", key=True), P("ring", at="target", r0=8, r1=40, w=3)], "热风：热浪弧"),
    # Water
    "bubble": atk("water", [P("ring", at="caster", r0=4, r1=18, w=2, key=True)], tr("blob", "bubbles"), [P("debris", at="target", n=6, style="bubbles", key=True)], "泡沫：泡泡破裂"),
    "bubble_beam": atk("water", [P("fan", at="caster", n=3, spread=20, len=50, key=True)], tr("blob", "bubbles", 1.1), [P("debris", at="target", n=10, style="bubbles", key=True), P("glyph", at="target", g="arrow_down", size=12, color="#a88bff")], "泡沫光线：泡串 + 减速"),
    "surf": atk("water", [P("arcs", at="caster", n=4, spread=120, len=80, key=True)], tr("none", "none"), [P("ring", at="point", r0=20, r1=110, w=8, squash=0.5, key=True), P("debris", at="point", n=12, style="drops")], "冲浪：大浪弧"),
    "withdraw": atk("water", [P("dome", at="caster", r=32, life=0.5, key=True)], tr("none", "none"), [P("ring", at="caster", r0=30, r1=16, w=3)], "缩入壳中", aura={"id": "guard_up"}),
    "waterfall": atk("water", [P("pillar", at="caster_feet", key=True)], tr("none", "none"), [P("debris", at="target", n=10, style="drops", key=True), P("slash", at="target", n=1, len=50, w=8, angle=90)], "攀瀑：竖直水柱"),
    "scald": atk("water", [P("sparks", at="caster", n=5, reach=20, color="#ffd0a0", key=True)], tr("droplet", "smoke"), [P("elemental", at="target", key=True), P("glyph", at="target", g="flame", size=11, color="#ff8a3d")], "热水：带灼伤"),
    # Grass
    "vine_whip": atk("grass", [P("ring", at="caster", r0=4, r1=20, w=2, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#6cd36c", life=0.3, key=True)]), [P("slash", at="target", n=2, len=44, w=4, angle=30, key=True)], "藤鞭：鞭痕"),
    "leech_seed": atk("grass", [P("ring", at="caster", r0=4, r1=18, w=2, key=True)], tr("blob", "line"), [P("orbit", at="target", n=3, r=20, shape="leaf", spin=1.5, life=0.8, key=True)], "寄生种子", aura={"id": "regen"}),
    "sleep_powder": atk("grass", [P("spiral", at="caster", r=28, turns=1.0, n=2, color="#c8a0ff", key=True)], tr("none", "none", beam=[P("arcs", from_="caster", at="target", n=3, spread=40, color="#c8a0ff", life=0.5)]), [P("debris", at="target", n=10, style="powder", color="#c8a0ff", key=True), P("glyph", at="target", g="zzz", size=14, life=0.9, key=True)], "催眠粉：紫粉 + Zzz", aura={"id": "zzz"}),
    "stun_spore": atk("grass", [P("spiral", at="caster", r=28, turns=1.0, n=2, color="#ffe14d", key=True)], tr("none", "none", beam=[P("arcs", from_="caster", at="target", n=3, spread=40, color="#ffe14d", life=0.5)]), [P("debris", at="target", n=10, style="powder", color="#ffe14d", key=True), P("lattice", at="target", r=26, life=0.6)], "麻痹粉：黄粉 + 电网", aura={"id": "static"}),
    "poison_powder": atk("grass", [P("spiral", at="caster", r=28, turns=1.0, n=2, color="#be67df", key=True)], tr("none", "none", beam=[P("arcs", from_="caster", at="target", n=3, spread=40, color="#be67df", life=0.5)]), [P("debris", at="target", n=10, style="powder", color="#be67df", key=True)], "毒粉", aura={"id": "bubbles"}),
    "mega_drain": atk("grass", [P("ring", at="caster", r0=4, r1=22, w=2, key=True)], tr("orb", "leaves"), [P("converge", at="target", n=8, r0=40, color="#7dff9a", key=True)], "超级吸取：反向吸光"),
    "petal_dance": atk("grass", [P("orbit", at="caster", n=6, r=34, shape="leaf", spin=6.0, color="#ffb6df", life=0.8, key=True)], tr("leaf", "leaves"), [P("orbit", at="target", n=5, r=28, shape="leaf", spin=8.0, color="#ffb6df", life=0.5, key=True)], "花瓣舞"),
    # Electric
    "thunder": atk("electric", [P("converge", at="caster", n=10, r0=70, key=True)], tr("bolt", "sparks", 1.5), [P("bolt", from_="sky", at="point", n=1, w=12, life=0.5, key=True), P("flash", at="point", r=80, life=0.25, key=True)], "打雷：一道粗雷"),
    "spark": atk("electric", [P("afterimage", at="caster", n=2, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#ffe14d", life=0.3, key=True)]), [P("sparks", at="target", n=12, reach=32, key=True)], "电光：带电冲撞"),
    "thunder_punch": atk("electric", [P("glyph", at="caster", g="fist", size=12, color="#ffe14d", key=True)], tr("none", "none"), [P("starburst", at="target", n=4, r=26, color="#ffe14d", key=True), P("bolt", from_="sky", at="target", n=1, w=4, life=0.3)], "雷电拳"),
    "discharge": atk("electric", [P("arcs", at="caster", n=5, spread=360, len=60, key=True)], tr("none", "none"), [P("sparks", at="target", n=10, reach=30, key=True)], "放电：全向电环"),
    # Bug
    "bug_bite": atk("bug", [P("ring", at="caster", r0=4, r1=16, w=2, key=True)], tr("none", "none"), [P("slash", at="target", n=2, len=26, w=4, angle=60, key=True)], "虫咬：上下咬痕"),
    "string_shot": atk("bug", [P("ring", at="caster", r0=4, r1=16, w=2, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#f4f7f5", life=0.4, key=True)]), [P("lattice", at="target", r=24, color="#f4f7f5", life=0.6, key=True)], "吐丝：丝网（减速）", aura={"id": "slow"}),
    "pin_missile": atk("bug", [P("fan", at="caster", n=4, spread=24, len=50, key=True)], tr("needle", "line"), [P("sparks", at="target", n=6, reach=22, key=True)], "飞弹针：多针"),
    "twineedle": atk("bug", [P("fan", at="caster", n=2, spread=12, len=40, key=True)], tr("needle", "line"), [P("glyph", at="target", g="drop", size=10, color="#be67df", key=True)], "双针：带毒"),
    "x_scissor": atk("bug", [P("speedlines", at="caster", n=3, len=26, key=True)], tr("none", "none"), [P("slash", at="target", n=2, len=50, w=6, angle=45, cross=True, key=True)], "十字剪：X 形斩"),
    "signal_beam": atk("bug", [P("converge", at="caster", n=6, r0=40, key=True)], tr("ring", "sparkle"), [P("spiral", at="target", r=24, turns=1.5, n=2, key=True)], "信号光束"),
    # Poison
    "poison_sting": atk("poison", [P("ring", at="caster", r0=4, r1=16, w=2, key=True)], tr("needle", "line"), [P("glyph", at="target", g="drop", size=11, color="#be67df", key=True)], "毒针", aura={"id": "bubbles"}),
    "acid": atk("poison", [P("ring", at="caster", r0=4, r1=20, w=2, key=True)], tr("blob", "bubbles"), [P("debris", at="target", n=8, style="drops", color="#be67df", key=True)], "溶解液：飞溅"),
    "sludge_bomb": atk("poison", [P("converge", at="caster", n=6, r0=40, color="#be67df", key=True)], tr("blob", "bubbles", 1.3), [P("ring", at="target", r0=10, r1=50, w=6, color="#be67df", key=True), P("debris", at="target", n=10, style="bubbles", color="#be67df")], "污泥炸弹"),
    "toxic": atk("poison", [P("spiral", at="caster", r=26, turns=1.5, n=2, color="#be67df", key=True)], tr("none", "none", beam=[P("arcs", from_="caster", at="target", n=3, spread=30, color="#be67df", life=0.5)]), [P("glyph", at="target", g="skull", size=14, color="#be67df", key=True)], "剧毒", aura={"id": "bubbles"}),
    "smog": atk("poison", [P("arcs", at="caster", n=3, spread=70, len=50, color="#9a7aa8", key=True)], tr("none", "none"), [P("debris", at="target", n=12, style="powder", color="#9a7aa8", key=True)], "浊雾"),
    # Ground
    "mud_slap": atk("ground", [P("ring", at="caster", r0=4, r1=18, w=2, key=True)], tr("clod", "dust"), [P("debris", at="target", n=8, style="dirt", key=True)], "掷泥"),
    "earthquake": atk("ground", [P("cracks", at="caster_feet", n=4, len=40, key=True)], tr("none", "none"), [P("cracks", at="point", n=10, len=110, key=True), P("ring", at="point", r0=20, r1=130, w=8, squash=0.45, key=True)], "地震：全向裂地"),
    "dig": atk("ground", [P("debris", at="caster_feet", n=8, style="dirt", key=True)], tr("none", "none"), [P("cracks", at="target_feet", n=6, len=40, key=True), P("debris", at="target", n=10, style="dirt")], "挖洞：钻出"),
    "sand_attack": atk("ground", [P("fan", at="caster", n=5, spread=40, len=50, color="#c79a63", key=True)], tr("none", "none"), [P("debris", at="target", n=10, style="powder", color="#e0c08f", key=True)], "泼沙"),
    "bone_club": atk("ground", [P("orbit", at="caster", n=1, r=24, shape="blade", spin=12.0, color="#f0e6d0", life=0.4, key=True)], tr("rock", "dust"), [P("starburst", at="target", n=4, r=24, color="#f0e6d0", key=True)], "骨棒"),
    # Rock
    "rock_throw": atk("rock", [P("ring", at="caster", r0=4, r1=18, w=2, key=True)], tr("rock", "dust"), [P("debris", at="target", n=8, style="rock", key=True)], "落石"),
    "rock_slide": atk("rock", [P("glyph", at="caster", g="arrow_down", size=12, color="#b5aa8a", key=True)], tr("none", "none"), [P("debris", at="point", n=14, style="rock", key=True), P("ring", at="point", r0=10, r1=70, w=5, squash=0.45)], "岩崩：落石群"),
    "rock_tomb": atk("rock", [P("ring", at="caster", r0=4, r1=18, w=2, key=True)], tr("rock", "dust", 1.2), [P("lattice", at="target", r=28, color="#b5aa8a", key=True)], "岩石封锁：石笼（减速）", aura={"id": "slow"}),
    "stone_edge": atk("rock", [P("cracks", at="caster_feet", n=3, len=30, key=True)], tr("shard", "dust", 1.2), [P("starburst", at="target", n=6, r=34, color="#b5aa8a", key=True)], "尖石攻击：尖刺"),
    # Psychic
    "confusion": atk("psychic", [P("spiral", at="caster", r=22, turns=1.0, n=1, key=True)], tr("ring", "ghost"), [P("spiral", at="target", r=28, turns=2.0, n=2, key=True)], "念力：螺旋"),
    "psychic": atk("psychic", [P("arcs", at="caster", n=3, spread=360, len=40, key=True), P("glyph", at="caster", g="eye", size=14)], tr("ring", "ghost", 1.3), [P("ring", at="target", r0=40, r1=6, w=5, key=True), P("spiral", at="target", r=36, turns=2.5, n=3)], "精神强念：内收环"),
    "psybeam": atk("psychic", [P("converge", at="caster", n=6, r0=40, key=True)], tr("ring", "sparkle"), [P("starburst", at="target", n=7, r=26, color="#ff7dc7", key=True)], "幻象光线"),
    "hypnosis": atk("psychic", [P("spiral", at="caster", r=30, turns=2.0, n=1, color="#c8a0ff", key=True)], tr("none", "none", beam=[P("arcs", from_="caster", at="target", n=4, spread=30, color="#c8a0ff", life=0.6, key=True)]), [P("glyph", at="target", g="zzz", size=14, key=True)], "催眠术", aura={"id": "zzz"}),
    "amnesia": atk("psychic", [P("glyph", at="caster", g="eye", size=16, key=True), P("ring", at="caster", r0=30, r1=10, w=3)], tr("none", "none"), [P("starburst", at="caster", n=5, r=22)], "瞬间失忆", aura={"id": "guard_up"}),
    "rest": atk("psychic", [P("glyph", at="caster", g="zzz", size=16, key=True)], tr("none", "none"), [P("plus", at="caster", n=8, color="#7dff9a", key=True)], "睡觉", aura={"id": "zzz"}),
    "calm_mind": atk("psychic", [P("converge", at="caster", n=10, r0=60, color="#ff7dc7", key=True), P("glyph", at="caster", g="eye", size=14)], tr("none", "none"), [P("ring", at="caster", r0=30, r1=8, w=3)], "冥想"),
    # Ghost
    "lick": atk("ghost", [P("ring", at="caster", r0=4, r1=16, w=2, key=True)], tr("none", "none"), [P("slash", at="target", n=1, len=30, w=8, angle=80, color="#ff9ad0", key=True), P("lattice", at="target", r=20, life=0.4)], "舌舔（麻痹）", aura={"id": "static"}),
    "shadow_ball": atk("ghost", [P("converge", at="caster", n=8, r0=40, color="#6b4fa8", key=True)], tr("wisp", "ghost", 1.3), [P("spiral", at="target", r=34, turns=1.5, n=3, color="#6b4fa8", key=True), P("flash", at="target", r=24, color="#3a2a5a")], "暗影球"),
    "night_shade": atk("ghost", [P("glyph", at="caster", g="eye", size=14, color="#a58beb", key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#a58beb", life=0.35, key=True)]), [P("ring", at="target", r0=34, r1=6, w=5, color="#6b4fa8", key=True)], "黑夜魔影"),
    "confuse_ray": atk("ghost", [P("orbit", at="caster", n=3, r=22, shape="orb", spin=4.0, color="#ffe14d", key=True)], tr("wisp", "ghost"), [P("stars", at="target", n=3, r=20, life=0.8, key=True)], "奇异之光", aura={"id": "stars"}),
    # Fairy
    "fairy_wind": atk("fairy", [P("arcs", at="caster", n=3, spread=50, len=44, color="#ffb6df", key=True)], tr("crescent", "sparkle"), [P("elemental", at="target", key=True)], "妖精之风"),
    "moonblast": atk("fairy", [P("converge", at="caster", n=10, r0=60, color="#ffe6f4", key=True), P("glyph", at="caster", g="moon", size=16)], tr("star", "sparkle", 1.4), [P("starburst", at="target", n=8, r=40, color="#ffb6df", key=True), P("flash", at="target", r=36, color="#ffe6f4")], "月亮之力"),
    "dazzling_gleam": atk("fairy", [P("flash", at="caster", r=40, color="#ffe6f4", key=True)], tr("none", "none"), [P("starburst", at="point", n=10, r=60, color="#ffb6df", key=True)], "魔法闪耀"),
    "charm": atk("fairy", [P("glyph", at="caster", g="heart", size=14, color="#ff9ad0", key=True)], tr("none", "none"), [P("glyph", at="target", g="arrow_down", size=14, color="#ff8a7a", key=True)], "撒娇：攻击下降"),
    "sweet_kiss": atk("fairy", [P("glyph", at="caster", g="heart", size=12, key=True)], tr("star", "sparkle"), [P("stars", at="target", n=3, r=20, color="#ffb6df", key=True)], "天使之吻", aura={"id": "stars"}),
    "draining_kiss": atk("fairy", [P("glyph", at="caster", g="heart", size=10, key=True)], tr("orb", "sparkle"), [P("converge", at="target", n=8, r0=40, color="#ffb6df", key=True)], "吸取之吻"),
    # Fighting
    "karate_chop": atk("fighting", [P("glyph", at="caster", g="fist", size=12, key=True)], tr("none", "none"), [P("slash", at="target", n=1, len=50, w=9, angle=-80, key=True), P("crit_marker", at="target")], "空手劈：竖斩（易暴击）"),
    "low_kick": atk("fighting", [P("speedlines", at="caster", n=3, len=24, key=True)], tr("none", "none"), [P("cracks", at="target_feet", n=3, len=24, color="#f2795d", key=True), P("starburst", at="target_feet", n=4, r=20)], "踢倒：脚下冲击"),
    "double_kick": atk("fighting", [P("speedlines", at="caster", n=2, len=24, key=True)], tr("none", "none"), [P("starburst", at="target", n=4, r=20, key=True), P("starburst", at="target", n=4, r=26, delay=0.12)], "二连踢：两次冲击"),
    "submission": atk("fighting", [P("afterimage", at="caster", n=2, key=True)], tr("none", "none"), [P("spiral", at="target", r=28, turns=1.0, n=2, color="#f2795d", key=True), P("starburst", at="target", n=6, r=30)], "地狱翻滚"),
    "focus_blast": atk("fighting", [P("converge", at="caster", n=12, r0=70, color="#f2795d", key=True)], tr("orb", "line", 1.4), [P("flash", at="point", r=50, key=True), P("ring", at="point", r0=10, r1=80, w=8)], "真气弹"),
    "bulk_up": atk("fighting", [P("glyph", at="caster", g="fist", size=16, color="#ff6b5e", key=True), P("ring", at="caster", r0=10, r1=40, w=4, color="#f2795d")], tr("none", "none"), [P("starburst", at="caster", n=6, r=30, color="#ff6b5e")], "健美", aura={"id": "blades"}),
    # Flying
    "gust": atk("flying", [P("spiral", at="caster", r=22, turns=1.0, n=2, key=True)], tr("crescent", "wind"), [P("spiral", at="target", r=26, turns=1.2, n=2, key=True)], "起风：风旋"),
    "wing_attack": atk("flying", [P("glyph", at="caster", g="wing", size=14, key=True)], tr("none", "none"), [P("slash", at="target", n=2, len=44, w=5, angle=-20, key=True)], "翅膀攻击"),
    "peck": atk("flying", [P("ring", at="caster", r0=4, r1=14, w=2, key=True)], tr("none", "none"), [P("starburst", at="target", n=3, r=18, key=True)], "啄"),
    "drill_peck": atk("flying", [P("spiral", at="caster", r=16, turns=2.0, n=1, key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", life=0.3, key=True)]), [P("spiral", at="target", r=20, turns=3.0, n=1, key=True), P("starburst", at="target", n=4, r=22)], "啄钻"),
    "aerial_ace": atk("flying", [P("afterimage", at="caster", n=2, key=True)], tr("none", "none"), [P("slash", at="target", n=1, len=60, w=6, angle=-60, key=True), P("flash", at="target", r=20)], "燕返：必中斩"),
    "air_slash": atk("flying", [P("ring", at="caster", r0=4, r1=18, w=2, key=True)], tr("crescent", "wind", 1.2), [P("slash", at="target", n=2, len=40, w=4, angle=0, key=True), P("stars", at="target", n=2, r=16, life=0.5)], "空气斩（畏缩）"),
    # Ice
    "ice_beam": atk("ice", [P("converge", at="caster", n=8, r0=50, color="#e8fbff", key=True)], tr("shard", "sparkle", 1.2), [P("lattice", at="target", r=28, color="#9ee8ff", key=True), P("starburst", at="target", n=6, r=30, color="#e8fbff")], "冰冻光束：冰晶格"),
    "powder_snow": atk("ice", [P("arcs", at="caster", n=3, spread=60, len=40, color="#e8fbff", key=True)], tr("none", "none"), [P("debris", at="target", n=12, style="powder", color="#e8fbff", key=True)], "细雪"),
    "aurora_beam": atk("ice", [P("spiral", at="caster", r=24, turns=1.0, n=3, color="#c8f0ff", key=True)], tr("ring", "sparkle"), [P("ring", at="target", r0=8, r1=44, w=6, color="#c8f0ff", key=True), P("glyph", at="target", g="arrow_down", size=11, color="#ff8a7a")], "极光束：攻击下降"),
    "blizzard": atk("ice", [P("pillar", at="caster_feet", color="#e8fbff", key=True)], tr("shard", "sparkle", 1.5), [P("debris", at="point", n=16, style="powder", color="#e8fbff", key=True), P("spiral", at="point", r=80, turns=1.5, n=3, color="#c8f0ff", key=True)], "暴风雪"),
    "ice_punch": atk("ice", [P("glyph", at="caster", g="fist", size=12, color="#9ee8ff", key=True)], tr("none", "none"), [P("starburst", at="target", n=6, r=26, color="#9ee8ff", key=True), P("lattice", at="target", r=18, life=0.4)], "冰冻拳"),
    # Dragon
    "dragon_rage": atk("dragon", [P("spiral", at="caster", r=26, turns=1.0, n=2, color="#7b6cff", key=True)], tr("orb", "spiral"), [P("elemental", at="target", key=True), P("ring", at="target", r0=8, r1=40, w=5, color="#7b6cff")], "龙之怒"),
    "twister": atk("dragon", [P("spiral", at="caster", r=20, turns=2.0, n=1, key=True)], tr("none", "none"), [P("spiral", at="point", r=60, turns=2.5, n=4, key=True)], "龙卷风", aura={"id": "stars"}),
    "dragon_breath": atk("dragon", [P("converge", at="caster", n=6, r0=40, color="#7b6cff", key=True)], tr("orb", "spiral", 1.2), [P("fan", at="target", n=5, spread=60, len=40, color="#7b6cff", key=True), P("lattice", at="target", r=20, life=0.4)], "龙息（麻痹）", aura={"id": "static"}),
    "dragon_claw": atk("dragon", [P("speedlines", at="caster", n=3, len=28, key=True)], tr("none", "none"), [P("slash", at="target", n=3, len=48, w=5, angle=-40, color="#7b6cff", key=True)], "龙爪"),
    "dragon_dance": atk("dragon", [P("orbit", at="caster", n=4, r=32, shape="orb", spin=5.0, color="#7b6cff", key=True), P("speedlines", at="caster", n=4, len=34)], tr("none", "none"), [P("starburst", at="caster", n=6, r=28, color="#7b6cff")], "龙之舞", aura={"id": "afterimage"}),
    # Dark
    "bite": atk("dark", [P("ring", at="caster", r0=4, r1=16, w=2, key=True)], tr("none", "none"), [P("slash", at="target", n=2, len=36, w=6, angle=90, jaws=True, key=True), P("stars", at="target", n=2, r=16, life=0.5)], "咬住：上下颚"),
    "crunch": atk("dark", [P("glyph", at="caster", g="fang", size=14, key=True)], tr("none", "none"), [P("slash", at="target", n=2, len=44, w=9, angle=90, jaws=True, key=True), P("cracks", at="target", n=4, len=24, color="#6e5a7e")], "咬碎"),
    "pursuit": atk("dark", [P("afterimage", at="caster", n=3, color="#6e5a7e", key=True)], tr("none", "none", beam=[P("streak", from_="caster", at="target", color="#6e5a7e", life=0.35, key=True)]), [P("flash", at="target", r=22, color="#3a2a5a", key=True)], "追打"),
    "dark_pulse": atk("dark", [P("arcs", at="caster", n=4, spread=360, len=50, color="#6e5a7e", key=True)], tr("ring", "ghost"), [P("ring", at="target", r0=8, r1=44, w=6, color="#6e5a7e", key=True)], "恶之波动"),
    "nasty_plot": atk("dark", [P("glyph", at="caster", g="eye", size=16, color="#ff6b5e", key=True), P("converge", at="caster", n=8, r0=50, color="#6e5a7e")], tr("none", "none"), [P("ring", at="caster", r0=30, r1=8, w=3, color="#6e5a7e")], "诡计", aura={"id": "blades"}),
    # Steel
    "metal_claw": atk("steel", [P("glyph", at="caster", g="sword", size=12, color="#b8c4cc", key=True)], tr("none", "none"), [P("slash", at="target", n=3, len=38, w=4, angle=-45, color="#e8eef2", key=True), P("starburst", at="target", n=4, r=20, color="#ffffff")], "金属爪"),
    "iron_tail": atk("steel", [P("spiral", at="caster", r=24, turns=1.0, n=1, color="#b8c4cc", key=True)], tr("none", "none"), [P("slash", at="target", n=1, len=60, w=10, angle=15, color="#e8eef2", key=True), P("cracks", at="target_feet", n=3, len=26, color="#b8c4cc")], "铁尾"),
    "iron_defense": atk("steel", [P("glyph", at="caster", g="shield", size=18, color="#b8c4cc", key=True), P("starburst", at="caster", n=4, r=30, color="#ffffff")], tr("none", "none"), [P("ring", at="caster", r0=36, r1=20, w=5, color="#b8c4cc")], "铁壁", aura={"id": "guard_up"}),
    "flash_cannon": atk("steel", [P("converge", at="caster", n=10, r0=50, color="#e8eef2", key=True)], tr("ring", "line", 1.3), [P("flash", at="target", r=40, color="#ffffff", key=True), P("starburst", at="target", n=8, r=34, color="#b8c4cc")], "加农光炮"),
    "steel_wing": atk("steel", [P("glyph", at="caster", g="wing", size=14, color="#b8c4cc", key=True)], tr("none", "none"), [P("slash", at="target", n=2, len=44, w=5, angle=-15, color="#e8eef2", key=True)], "钢翼"),
}
for k, v in canon.items():
    if k not in profiles:
        profiles[k] = v


# --- Profiles referenced by data/moves_canon.json
# Compact form: (type, cast, travel, impact, aura, note), with these short names for primitives
def R(r0=6, r1=34, w=3, at="target", **kw): return P("ring", at=at, r0=r0, r1=r1, w=w, **kw)
def SP(n=8, reach=30, at="target", **kw): return P("sparks", at=at, n=n, reach=reach, **kw)
def FL(r=30, at="target", **kw): return P("flash", at=at, r=r, **kw)
def SB(n=6, r=28, at="target", **kw): return P("starburst", at=at, n=n, r=r, **kw)
def BS(n=1, w=6, at="target", **kw): return P("bolt", from_="sky", at=at, n=n, w=w, **kw)
def AR(n=3, spread=60, len_=50, at="caster", **kw): return P("arcs", at=at, n=n, spread=spread, len=len_, **kw)
def ARB(n=3, spread=40, **kw): return P("arcs", from_="caster", at="target", n=n, spread=spread, life=0.5, **kw)
def OB(shape="orb", n=3, r=28, spin=5.0, at="caster", **kw): return P("orbit", at=at, n=n, r=r, shape=shape, spin=spin, **kw)
def CV(n=10, r0=60, at="caster", **kw): return P("converge", at=at, n=n, r0=r0, **kw)
def GL(g, size=13, at="caster", **kw): return P("glyph", at=at, g=g, size=size, **kw)
def SL(n=4, len_=34, at="caster", **kw): return P("speedlines", at=at, n=n, len=len_, **kw)
def AI(n=2, at="caster", **kw): return P("afterimage", at=at, n=n, **kw)
def SX(n=2, len_=40, w=5, angle=-40, at="target", **kw): return P("slash", at=at, n=n, len=len_, w=w, angle=angle, **kw)
def CK(n=5, len_=40, at="target", **kw): return P("cracks", at=at, n=n, len=len_, **kw)
def LT(r=26, at="target", **kw): return P("lattice", at=at, r=r, **kw)
def SPI(r=28, turns=1.5, n=2, at="target", **kw): return P("spiral", at=at, r=r, turns=turns, n=n, **kw)
def ST(n=3, r=18, at="target", **kw): return P("stars", at=at, n=n, r=r, **kw)
def CM(at="target"): return P("crit_marker", at=at)
def EL(at="target", **kw): return P("elemental", at=at, **kw)
def PL(n=8, at="target", **kw): return P("plus", at=at, n=n, color="#7dff9a", **kw)
def DM(r=44, at="target", **kw): return P("dome", at=at, r=r, **kw)
def PI(at="caster_feet", **kw): return P("pillar", at=at, **kw)
def STK(**kw): return P("streak", from_="caster", at="target", life=0.35, **kw)
def FN(n=3, spread=30, len_=56, at="caster", **kw): return P("fan", at=at, n=n, spread=spread, len=len_, **kw)
def DB(style, n=10, at="target", **kw): return P("debris", at=at, n=n, style=style, **kw)
def K(x):
    x = dict(x); x["key"] = True; return x
def NO(beam=None): return tr("none", "none", beam=beam)

batch2 = {
    # Poison
    "acid_armor": ("poison", [K(DB("bubbles", 10, at="caster")), GL("shield", 15, color="#4fa3ff")], NO(), [R(30, 14, 4, at="caster")], {"id": "guard_up"}, "溶化：液化气泡 + 盾徽"),
    "acid_spray": ("poison", [K(FN(3, 24, 50))], tr("blob", "bubbles"), [K(DB("drops", 10, color="#be67df")), GL("mark", 11, at="target")], None, "酸液炸弹：溅射 + 标记"),
    "gunk_shot": ("poison", [K(CV(8, 50, color="#9a7aa8")), PI()], tr("blob", "smoke", 1.4), [K(DB("dirt", 12)), K(R(14, 90, 7, at="point")), FL(50, at="point", color="#be67df")], {"id": "bubbles"}, "垃圾射击"),
    "poison_fang": ("poison", [K(GL("fang", 13, color="#be67df"))], NO(), [K(SX(2, 38, 7, 90, jaws=True, color="#be67df")), GL("skull", 11, at="target", color="#be67df")], {"id": "bubbles"}, "剧毒牙：咬合 + 骷髅"),
    "poison_gas": ("poison", [K(FN(4, 50, 44, color="#9a7aa8"))], NO([ARB(3, 50, color="#9a7aa8")]), [K(DB("powder", 14, color="#9a7aa8")), SPI(26, 1.0, 2, color="#be67df")], {"id": "bubbles"}, "毒瓦斯：毒云"),
    "poison_jab": ("poison", [K(SL(3, 24))], NO(), [K(SX(1, 50, 6, -80, color="#be67df")), GL("drop", 11, at="target", color="#be67df"), SP(6, 22, color="#be67df")], {"id": "bubbles"}, "毒击：竖刺 + 毒滴"),
    "sludge": ("poison", [K(R(4, 18, 2, at="caster"))], tr("blob", "bubbles"), [K(DB("bubbles", 10, color="#be67df")), R(8, 40, 5)], {"id": "bubbles"}, "污泥攻击"),
    "sludge_wave": ("poison", [K(AR(4, 360, 60, color="#be67df"))], NO(), [K(R(20, 120, 8, at="point", squash=0.5)), DB("drops", 14, at="point", color="#be67df"), SPI(70, 1.5, 3, at="point")], None, "污泥波：全向浪潮"),
    "venoshock": ("poison", [K(CV(8, 50, color="#be67df"))], tr("blob", "line", 1.3), [K(DB("drops", 12, at="point", color="#be67df")), GL("skull", 14, at="point", color="#be67df"), R(10, 70, 6, at="point")], None, "毒液冲击"),
    # Flying
    "air_cutter": ("flying", [K(AR(2, 50, 40))], tr("crescent", "wind"), [K(SX(2, 42, 4, 10)), CM()], None, "空气利刃（易暴击）"),
    "brave_bird": ("flying", [K(AI(3)), GL("wing", 15)], tr("crescent", "wind", 1.6), [K(SB(8, 50, at="point")), FL(50, at="point"), SX(2, 60, 7, -30, at="point")], None, "勇鸟猛攻"),
    "feather_dance": ("flying", [K(OB("leaf", 5, 32, 3.0, color="#f4f7f5"))], NO([ARB(3, 40, color="#f4f7f5")]), [K(DB("powder", 12, color="#f4f7f5")), GL("arrow_down", 13, at="target", color="#ff8a7a")], {"id": "debuff"}, "羽毛舞：白羽 + 攻击下降"),
    "fly": ("flying", [K(PI()), SL(5, 40)], NO([STK()]), [K(SB(6, 34)), CK(4, 30, at="target_feet")], None, "飞翔：升空俯冲"),
    "hurricane": ("flying", [K(SPI(24, 2.0, 2, at="caster"))], NO(), [K(SPI(90, 2.5, 4, at="point")), DB("powder", 14, at="point", color="#e8fbff"), ST(3, 20)], {"id": "stars"}, "暴风：大旋风"),
    "pluck": ("flying", [K(R(4, 14, 2, at="caster"))], NO(), [K(SX(1, 30, 5, 70)), DB("powder", 6, color="#ffd23f")], None, "啄食"),
    "roost": ("flying", [K(OB("leaf", 6, 30, 2.0, color="#f4f7f5"))], NO(), [K(PL(8, at="caster")), R(8, 40, 3, at="caster_feet", squash=0.45, color="#7dff9a")], {"id": "regen"}, "羽栖：羽毛环绕 + 回复"),
    "tailwind": ("flying", [K(SPI(30, 1.5, 3, at="caster")), SL(5, 44)], NO(), [AR(3, 120, 60, at="caster")], {"id": "afterimage", "color": "#a8c8ff"}, "顺风：风旋 + 加速残影"),
    # Water
    "aqua_jet": ("water", [K(AI(2)), SL(5, 40)], NO([STK(color="#9fd8ff")]), [K(DB("drops", 8)), FL(22)], None, "水流喷射：高速水迹"),
    "aqua_ring": ("water", [K(SPI(30, 1.2, 3, at="caster", color="#9fd8ff")), R(8, 40, 3, at="caster_feet", squash=0.45)], NO(), [K(OB("orb", 5, 30, 2.5, at="target")), PL(6)], {"id": "regen", "color": "#4aa8ff"}, "水流环：水环 + 回复"),
    "crabhammer": ("water", [K(GL("fist", 14, color="#4aa8ff"))], tr("droplet", "bubbles", 1.3), [K(SX(1, 60, 10, -70, at="point")), CM(at="point"), DB("drops", 12, at="point")], None, "蟹钳锤（易暴击）"),
    "life_dew": ("water", [K(DB("drops", 8, at="caster"))], NO(), [K(PL(8)), DB("drops", 8, at="target", color="#9fd8ff")], {"id": "regen"}, "生命水滴"),
    "rain_dance": ("water", [K(PI(color="#9fd8ff")), DB("drops", 14, at="caster")], NO(), [K(R(10, 70, 4, at="point", squash=0.45))], None, "求雨"),
    "razor_shell": ("water", [K(R(4, 18, 2, at="caster"))], NO(), [K(SX(2, 44, 5, 40, cross=True, color="#e8fbff")), GL("arrow_down", 11, at="target", color="#7e98c9")], {"id": "debuff"}, "贝壳刃：X 斩 + 防御下降"),
    "water_pulse": ("water", [K(AR(2, 60, 30))], tr("ring", "bubbles"), [K(R(8, 44, 5)), SPI(26, 1.5, 2), ST(2, 16)], {"id": "stars"}, "水之波动（混乱）"),
    "wave_crash": ("water", [K(SPI(26, 1.0, 2, at="caster"))], NO([STK(color="#9fd8ff")]), [K(DB("drops", 12)), K(R(10, 60, 6, at="target_feet", squash=0.5)), SB(6, 34)], None, "波动冲：浪头撞击"),
    # Normal
    "crush_claw": ("normal", [K(SL(3, 24))], NO(), [K(SX(3, 44, 5, -50)), GL("arrow_down", 11, at="target", color="#7e98c9")], {"id": "debuff"}, "撕裂爪：防御下降"),
    "double_hit": ("normal", [K(AI(2))], NO([STK()]), [K(SB(4, 22)), SB(4, 28, delay=0.12), SP(6, 24)], None, "二连击"),
    "echoed_voice": ("normal", [K(AR(3, 90, 50))], tr("ring", "line"), [K(R(8, 40, 4)), AR(2, 360, 30, at="target")], None, "回声：声波环"),
    "extreme_speed": ("normal", [K(AI(3)), SL(6, 50)], NO([STK()]), [K(FL(26)), SX(1, 56, 5, -20)], None, "神速：残影 + 白闪"),
    "fake_out": ("normal", [K(FL(24, at="caster"))], NO(), [K(ST(3, 18)), SB(5, 24)], {"id": "stars"}, "击掌奇袭：畏缩"),
    "follow_me": ("normal", [K(AR(3, 360, 40)), GL("mark", 14)], NO(), [K(DM(40, at="caster"))], {"id": "taunt"}, "看我嘛：嘲讽环"),
    "fury_attack": ("normal", [K(SL(3, 26))], NO([STK()]), [K(SB(3, 20)), SP(10, 26)], None, "乱击"),
    "fury_swipes": ("normal", [K(R(4, 16, 2, at="caster"))], NO(), [K(SX(4, 36, 3, -50)), SP(6, 22)], None, "乱抓"),
    "glare": ("normal", [K(GL("eye", 15, color="#ffe14d"))], NO([ARB(3, 30, color="#ffe14d")]), [K(LT(26, color="#ffe14d")), FL(22, color="#ffe14d")], {"id": "static"}, "大蛇瞪眼：瞪视 + 麻痹"),
    "helping_hand": ("normal", [K(GL("heart", 13, color="#ffb6df"))], NO([STK(color="#ffb6df")]), [K(GL("fist", 13, at="target", color="#ff6b5e")), R(8, 34, 3)], {"id": "blades"}, "帮助：攻击提升（队友）"),
    "horn_attack": ("normal", [K(SL(3, 26))], NO(), [K(SX(1, 50, 6, -90)), SB(4, 22)], None, "角撞"),
    "howl": ("normal", [K(AR(3, 360, 50)), GL("chevrons", 13, color="#ff6b5e")], NO(), [R(30, 10, 3, at="caster")], {"id": "blades"}, "长嚎：攻击提升"),
    "hyper_voice": ("normal", [K(AR(4, 120, 70))], NO(), [K(AR(3, 360, 80, at="point")), R(20, 100, 6, at="point"), FL(40, at="point")], None, "巨声：全向声波"),
    "leer": ("normal", [K(GL("eye", 15, color="#ff8a7a"))], NO([ARB(2, 30, color="#ff8a7a")]), [K(GL("arrow_down", 13, at="target", color="#7e98c9")), FL(18)], {"id": "debuff"}, "瞪眼：防御下降"),
    "pay_day": ("normal", [K(R(4, 18, 2, at="caster", color="#ffd23f"))], tr("star", "sparkle"), [K(SP(10, 30, color="#ffd23f")), SB(5, 22, color="#ffd23f")], None, "聚宝功：金币"),
    "rapid_spin": ("normal", [K(SPI(22, 2.0, 1, at="caster"))], NO([STK()]), [K(SPI(26, 2.0, 2)), SB(5, 24)], {"id": "afterimage"}, "高速旋转"),
    "sing": ("normal", [K(AR(3, 70, 50, color="#ffb6df"))], NO([ARB(4, 40, color="#ffb6df")]), [K(GL("zzz", 14, at="target")), ST(2, 16, color="#ffb6df")], {"id": "zzz"}, "唱歌：音波 + 睡眠"),
    "slack_off": ("normal", [K(GL("zzz", 13, color="#7dff9a"))], NO(), [K(PL(8, at="caster")), R(8, 40, 3, at="caster_feet", squash=0.45, color="#7dff9a")], {"id": "regen"}, "偷懒"),
    "slam": ("normal", [K(SL(3, 30))], NO(), [K(SB(6, 30)), CK(4, 30, at="target_feet")], None, "摔打"),
    "strength": ("normal", [K(GL("fist", 15))], NO(), [K(SB(7, 36)), CK(5, 34, at="target_feet"), FL(24)], None, "怪力"),
    "super_fang": ("normal", [K(GL("fang", 14))], tr("none", "none", 1.3), [K(SX(2, 50, 9, 90, jaws=True, at="point")), FL(30, at="point")], None, "愤怒门牙"),
    "tail_whip": ("normal", [K(SPI(20, 1.0, 1, at="caster"))], NO(), [K(GL("arrow_down", 13, at="target", color="#7e98c9")), AR(2, 60, 30, at="target")], {"id": "debuff"}, "摇尾巴：防御下降"),
    "take_down": ("normal", [K(AI(3))], NO([STK()]), [K(SB(6, 34)), SB(3, 18, at="caster")], None, "猛撞：反冲"),
    "thrash": ("normal", [K(SL(5, 40))], NO(), [K(SB(7, 50, at="point")), CK(6, 60, at="point"), SX(3, 50, 6, -40, at="point")], None, "大闹一番"),
    "tri_attack": ("normal", [K(FN(3, 30, 60))], tr("orb", "sparkle"), [K(EL()), SP(8, 26), FL(20)], None, "三重攻击"),
    # Fighting
    "circle_throw": ("fighting", [K(SPI(24, 1.0, 1, at="caster"))], NO(), [K(SPI(30, 1.5, 2)), SB(5, 26)], None, "巴投"),
    "close_combat": ("fighting", [K(SL(6, 40))], NO(), [K(SB(8, 50, at="point")), SX(4, 50, 6, 45, cross=True, at="point"), FL(40, at="point")], None, "近身战"),
    "cross_chop": ("fighting", [K(GL("fist", 14))], tr("none", "none", 1.2), [K(SX(2, 60, 8, 45, cross=True, at="point")), CM(at="point")], None, "十字劈（易暴击）"),
    "dynamic_punch": ("fighting", [K(GL("fist", 16)), CV(8, 50)], NO(), [K(SB(8, 50, at="point")), ST(3, 22, at="point"), R(10, 80, 6, at="point")], {"id": "stars"}, "爆裂拳（混乱）"),
    "hammer_arm": ("fighting", [K(GL("fist", 15))], NO(), [K(CK(5, 40, at="target_feet")), SB(6, 30)], None, "臂锤"),
    "quick_guard": ("fighting", [K(DM(36, at="caster")), SL(4, 30)], NO(), [K(DM(42, at="caster"))], None, "快速防守"),
    "revenge": ("fighting", [K(GL("fist", 13, color="#ff6b5e"))], NO([STK()]), [K(SB(6, 32)), FL(26)], None, "报复"),
    "superpower": ("fighting", [K(CV(10, 60)), GL("fist", 15)], NO(), [K(SB(8, 40)), FL(34), CK(5, 40, at="target_feet")], None, "蛮力"),
    "vital_throw": ("fighting", [K(SPI(22, 1.0, 1, at="caster"))], NO(), [K(CK(4, 34, at="target_feet")), SPI(26, 1.0, 1)], None, "借力摔"),
    # Electric
    "charge_beam": ("electric", [K(CV(10, 50))], tr("ring", "sparks"), [K(SP(10, 32)), R(8, 40, 4)], None, "充电光束"),
    "eerie_impulse": ("electric", [K(AR(3, 360, 50))], NO([ARB(3, 40)]), [K(GL("arrow_down", 13, at="target", color="#c98a7e")), SP(8, 24)], {"id": "debuff"}, "怪异电波：攻击下降"),
    "electro_ball": ("electric", [K(SP(6, 24, at="caster"))], tr("orb", "sparks", 1.3), [K(EL()), FL(30), SP(10, 32)], None, "电球"),
    "electroweb": ("electric", [K(FN(3, 30, 50))], tr("orb", "sparks"), [K(LT(28)), SP(8, 24)], {"id": "slow"}, "电网：网住减速"),
    "wild_charge": ("electric", [K(AI(2)), SP(8, 30, at="caster")], NO([STK(color="#ffe14d")]), [K(BS(1, 5)), SB(6, 30, color="#ffe14d")], None, "疯狂伏特"),
    "zap_cannon": ("electric", [K(CV(14, 70)), PI()], tr("orb", "sparks", 1.6), [K(FL(60, at="point")), K(LT(40, at="point")), BS(2, 7, at="point")], {"id": "static"}, "电磁炮：电网定身"),
    # Fire
    "fire_fang": ("fire", [K(GL("fang", 13, color="#ff8a3d"))], NO(), [K(SX(2, 38, 7, 90, jaws=True, color="#ff8a3d")), EL()], {"id": "flames"}, "火焰牙"),
    "flame_charge": ("fire", [K(AI(2)), SP(6, 24, at="caster", color="#ffb35e")], NO([STK()]), [K(EL()), GL("chevrons", 13, at="caster", color="#4fe0ff")], {"id": "afterimage", "color": "#ff8a3d"}, "蓄能焰袭：加速"),
    "flare_blitz": ("fire", [K(PI()), AI(3)], tr("flame", "smoke", 1.6), [K(EL(at="point", scale=2.2)), SB(8, 54, at="point", color="#ff8a3d"), FL(50, at="point")], {"id": "flames"}, "闪焰冲锋"),
    "incinerate": ("fire", [K(FN(4, 40, 56, color="#ff8a3d")), SP(8, 30, at="caster", color="#ffb35e")], tr("flame", "smoke"), [K(EL()), DB("powder", 8, color="#ffb35e")], None, "烧尽"),
    "inferno": ("fire", [K(PI())], tr("flame", "smoke", 1.5), [K(SPI(70, 2.0, 3, at="point", color="#ff8a3d")), EL(at="point", scale=2.0), R(20, 90, 6, at="point")], {"id": "flames"}, "炼狱：火焰漩涡"),
    "overheat": ("fire", [K(CV(14, 80, color="#ffb35e")), FL(30, at="caster", delay=0.5)], tr("flame", "smoke", 1.6), [K(FL(80, at="point")), EL(at="point", scale=2.4), CK(8, 80, at="point", color="#ff8a3d"), R(20, 110, 8, at="point")], None, "过热"),
    # Grass
    "bullet_seed": ("grass", [K(FN(4, 24, 50))], tr("clod", "leaves"), [K(SP(8, 24, color="#c8a060")), DB("dirt", 6)], None, "种子机关枪"),
    "energy_ball": ("grass", [K(CV(8, 50, color="#b8ff8a"))], tr("orb", "leaves", 1.2), [K(R(8, 44, 5)), SPI(28, 1.5, 2), FL(24, color="#b8ff8a")], None, "能量球"),
    "grass_knot": ("grass", [K(R(4, 18, 2, at="caster"))], NO(), [K(LT(24, at="target_feet")), CK(4, 28, at="target_feet", color="#6cd36c")], None, "打草结：脚下草结"),
    "leaf_blade": ("grass", [K(OB("leaf", 2, 24, 8.0))], NO(), [K(SX(1, 60, 6, -45)), CM()], None, "叶刃（易暴击）"),
    "leaf_storm": ("grass", [K(OB("leaf", 6, 34, 6.0))], NO(), [K(SPI(80, 2.0, 4, at="point")), OB("leaf", 8, 60, 7.0, at="point"), R(20, 100, 5, at="point")], None, "飞叶风暴"),
    "petal_blizzard": ("grass", [K(OB("leaf", 5, 30, 6.0, color="#ffb6df"))], tr("leaf", "leaves"), [K(DB("powder", 12, color="#ffb6df")), OB("leaf", 4, 24, 8.0, at="target", color="#ffb6df")], None, "落英缤纷"),
    "power_whip": ("grass", [K(R(4, 20, 2, at="caster"))], tr("none", "none", 1.3, beam=[STK(color="#6cd36c")]), [K(SX(2, 70, 7, 20, at="point")), CK(4, 40, at="point", color="#6cd36c")], None, "强力鞭打"),
    "seed_bomb": ("grass", [K(R(4, 20, 2, at="caster"))], tr("clod", "leaves", 1.2), [K(DB("dirt", 10)), R(8, 44, 5), EL()], None, "种子炸弹"),
    "spore": ("grass", [K(DB("powder", 10, at="caster", color="#c8a0ff"))], NO([ARB(3, 40, color="#c8a0ff")]), [K(DB("powder", 12, color="#c8a0ff")), K(GL("zzz", 14, at="target")), ST(2, 16, color="#c8a0ff")], {"id": "zzz"}, "蘑菇孢子：必睡"),
    # Bug
    "bug_buzz": ("bug", [K(AR(4, 360, 50))], NO(), [K(AR(4, 360, 80, at="point")), R(14, 90, 6, at="point"), GL("arrow_down", 12, at="point", color="#7e98c9")], None, "虫鸣：振翅声波"),
    "megahorn": ("bug", [K(SL(4, 34))], NO(), [K(SX(1, 56, 8, -90)), SB(7, 34), CK(3, 24, at="target_feet")], None, "超级角击"),
    "pollen_puff": ("bug", [K(CV(8, 40, color="#ffe9a0"))], tr("blob", "sparkle"), [K(PL(8)), DB("powder", 10, color="#ffe9a0")], {"id": "regen"}, "花粉团"),
    "quiver_dance": ("bug", [K(OB("leaf", 4, 30, 6.0, color="#ffe9a0")), SL(4, 30)], NO(), [SB(6, 28, at="caster", color="#ffe9a0")], {"id": "blades", "color": "#ffe9a0"}, "蝶舞"),
    "rage_powder": ("bug", [K(DB("powder", 12, at="caster", color="#ff8a3d")), GL("mark", 14, color="#ff8a3d")], NO(), [K(DM(42, at="caster"))], {"id": "taunt"}, "愤怒粉"),
    "struggle_bug": ("bug", [K(FN(3, 40, 44))], tr("needle", "line"), [K(GL("arrow_down", 12, at="target", color="#c98a7e")), SP(6, 22)], {"id": "debuff"}, "虫之抵抗：攻击下降"),
    "u_turn": ("bug", [K(SPI(20, 1.0, 1, at="caster"))], NO([STK()]), [K(SPI(26, 1.0, 2)), SB(4, 22), AI(2, at="target")], None, "急速折返"),
    # Psychic
    "future_sight": ("psychic", [K(GL("eye", 15)), CV(10, 60)], tr("ring", "ghost", 1.4), [K(FL(50, at="point")), R(14, 90, 6, at="point"), SPI(60, 2.0, 3, at="point")], None, "预知未来"),
    "light_screen": ("psychic", [K(DM(40, at="caster")), GL("shield", 14, color="#ffe9a0")], NO(), [K(DM(46, at="caster")), FL(30, at="caster", color="#ffe9a0")], {"id": "guard_up"}, "光墙"),
    "reflect": ("psychic", [K(DM(40, at="caster")), SB(5, 30, at="caster", color="#9fe6ff")], NO(), [K(DM(46, at="caster")), R(30, 50, 4, at="caster")], {"id": "guard_up"}, "反射壁"),
    "psyshock": ("psychic", [K(AR(2, 60, 40))], tr("ring", "ghost", 1.2), [K(LT(26, color="#ff7dc7")), SB(6, 26)], None, "精神冲击：念力晶格"),
    "zen_headbutt": ("psychic", [K(GL("eye", 13))], NO(), [K(SB(6, 30)), ST(2, 16), R(8, 36, 4)], None, "意念头锤"),
    # Ghost
    "hex": ("ghost", [K(GL("eye", 13, color="#a58beb"))], tr("wisp", "ghost"), [K(SPI(28, 1.5, 2, color="#6b4fa8")), GL("skull", 12, at="target", color="#a58beb")], None, "祸不单行"),
    "rage_fist": ("ghost", [K(GL("fist", 15, color="#a58beb")), CV(8, 50, color="#6b4fa8")], tr("wisp", "ghost", 1.4), [K(SB(8, 44, at="point", color="#a58beb")), SPI(50, 1.5, 3, at="point"), FL(36, at="point", color="#3a2a5a")], None, "愤怒之拳"),
    # Dark
    "night_slash": ("dark", [K(AI(2, color="#6e5a7e"))], NO(), [K(SX(1, 60, 6, -30, color="#c0a8e0")), CM(), FL(18, color="#3a2a5a")], None, "暗袭要害（易暴击）"),
    "sucker_punch": ("dark", [K(AI(2, color="#6e5a7e"))], NO([STK(color="#6e5a7e")]), [K(GL("fist", 13, at="target", color="#c0a8e0")), SB(4, 22, color="#8e7a9e")], None, "突袭"),
    # Rock
    "power_gem": ("rock", [K(CV(10, 50, color="#ffe9a0"))], tr("shard", "sparkle", 1.3), [K(SB(8, 40, at="point", color="#ffe9a0")), SP(10, 40, at="point", color="#ffe9a0"), FL(36, at="point", color="#fff8d0")], None, "力量宝石"),
    "rock_blast": ("rock", [K(FN(3, 24, 50))], tr("rock", "dust"), [K(DB("rock", 8)), SB(4, 22)], None, "岩石爆击"),
    "rock_polish": ("rock", [K(SB(5, 30, at="caster", color="#ffffff")), SL(5, 40)], NO(), [GL("chevrons", 13, at="caster", color="#4fe0ff")], {"id": "afterimage", "color": "#e0d6b8"}, "岩石打磨：加速"),
    "rollout": ("rock", [K(SPI(22, 2.0, 1, at="caster"))], NO([STK(color="#b5aa8a")]), [K(CK(4, 34, at="target_feet")), DB("rock", 8)], None, "滚动"),
    "smack_down": ("rock", [K(R(4, 18, 2, at="caster"))], tr("rock", "dust", 1.2), [K(CK(4, 30, at="target_feet")), GL("arrow_down", 13, at="target", color="#b5aa8a")], None, "击落"),
    "wide_guard": ("rock", [K(DM(46, at="caster")), AR(3, 360, 50)], NO(), [K(DM(52, at="caster"))], {"id": "guard_up"}, "广域防守"),
    # Ground
    "drill_run": ("ground", [K(SPI(18, 2.5, 1, at="caster"))], NO(), [K(SPI(24, 3.0, 1)), SX(1, 40, 5, -60), CM()], None, "直冲钻（易暴击）"),
    "earth_power": ("ground", [K(CK(4, 40, at="caster_feet"))], NO(), [K(CK(8, 90, at="point")), PI(at="point", color="#c79a63"), DB("dirt", 14, at="point")], None, "大地之力：地面喷发"),
    "mud_shot": ("ground", [K(FN(3, 24, 44, color="#8a6a45"))], tr("clod", "dust"), [K(DB("dirt", 10)), GL("arrow_down", 12, at="target", color="#a88bff")], {"id": "slow"}, "泥巴射击：减速"),
    "sand_tomb": ("ground", [K(SPI(24, 1.5, 2, at="caster", color="#e0c08f"))], NO([ARB(3, 40, color="#e0c08f")]), [K(SPI(30, 2.0, 3, color="#e0c08f")), DB("powder", 12, color="#e0c08f"), LT(26, color="#c79a63")], {"id": "slow"}, "流沙地狱"),
    # Ice
    "ice_shard": ("ice", [K(SL(3, 30, color="#e8fbff"))], tr("shard", "sparkle"), [K(SP(8, 26, color="#e8fbff")), SB(4, 20, color="#9ee8ff")], None, "冰砾（先制）"),
    "icicle_crash": ("ice", [K(GL("arrow_down", 14, color="#9ee8ff"))], NO(), [K(DB("rock", 14, at="point", color="#c8f0ff")), SB(6, 50, at="point", color="#e8fbff"), ST(3, 20, at="point")], None, "冰柱坠击"),
    "icicle_spear": ("ice", [K(FN(4, 24, 50, color="#e8fbff"))], tr("shard", "sparkle"), [K(SB(5, 24, color="#e8fbff")), LT(18, color="#9ee8ff")], None, "冰锥"),
    "icy_wind": ("ice", [K(AR(3, 70, 50, color="#e8fbff"))], tr("crescent", "sparkle"), [K(DB("powder", 12, color="#e8fbff")), GL("arrow_down", 12, at="target", color="#a88bff")], {"id": "slow"}, "冰冻之风：减速"),
    # Steel
    "heavy_slam": ("steel", [K(GL("arrow_down", 15, color="#b8c4cc"))], NO(), [K(SB(7, 40, color="#e8eef2")), CK(6, 46, at="target_feet", color="#b8c4cc"), FL(26)], None, "重磅冲撞"),
    "smart_strike": ("steel", [K(GL("sword", 14, color="#b8c4cc"))], NO(), [K(SX(1, 56, 6, -60, color="#e8eef2")), FL(22, color="#ffffff")], None, "修长之角（必中）"),
    # Fairy
    "disarming_voice": ("fairy", [K(AR(3, 80, 44, color="#ffb6df")), GL("heart", 12)], tr("star", "sparkle"), [K(SB(6, 28, color="#ffb6df")), GL("heart", 11, at="target")], None, "魅惑之声"),
    "moonlight": ("fairy", [K(GL("moon", 16, color="#ffe6f4")), CV(10, 60, color="#ffe6f4")], NO(), [K(PL(8, at="caster")), SB(6, 30, at="caster", color="#ffe6f4")], {"id": "regen"}, "月光：月光内聚 + 回复"),
    "play_rough": ("fairy", [K(ST(3, 18, at="caster", color="#ffb6df"))], NO(), [K(SB(8, 44, at="point", color="#ffb6df")), ST(4, 24, at="point"), SX(3, 44, 5, -45, at="point", color="#ffb6df")], None, "嬉闹"),
}
for k, (t, cast, travel, impact, aura, note) in batch2.items():
    if k not in profiles:
        profiles[k] = prof(t, cast, travel, impact, aura=aura, note=note)

# Type corrections, as in moves_canon
profiles["poison_powder"]["type"] = "poison"

# When two named profiles of a type share an outline, add an unused primitive to the impact
EXTRA = [P("stars", at="target", n=2, r=16, life=0.5), P("flash", at="target", r=20), P("spiral", at="target", r=20, turns=1.0, n=1),
         P("cracks", at="target_feet", n=3, len=24), P("converge", at="target", n=6, r0=36), P("lattice", at="target", r=18, life=0.4)]
def _sig(p):
    names = tuple(sorted(x["p"] for x in p["cast"])) + ("|",) + (p["travel"]["shape"],) + tuple(sorted(x["p"] for x in p["travel"].get("beam", []))) + ("|",) + tuple(sorted(x["p"] for x in p["impact"]))
    return names
def _template(k, v):
    return "alias_of" in v or k == "default" or k.startswith("roster_") or any(k.endswith(x) for x in ("_projectile", "_melee", "_signature", "_generic"))
_seen = {}
for k in list(profiles.keys()):
    v = profiles[k]
    if _template(k, v):
        continue
    key = (v["type"], _sig(v))
    if key in _seen:
        for extra in EXTRA:
            if extra["p"] in [x["p"] for x in v["impact"]]:
                continue
            v["impact"] = v["impact"] + [extra]
            key = (v["type"], _sig(v))
            if key not in _seen:
                print("dedupe", k, "vs", _seen[(v["type"], _sig(v))] if (v["type"], _sig(v)) in _seen else "", "+", extra["p"])
                break
    _seen[key] = k

data = {
    "schema_version": 1,
    "doc": "招式特效 profile（表现层维护）。每个 profile 由可组合基元组成：cast（起手 / 蓄力形状）、travel（弹道外观 shape / 拖尾 trail / 大小 size，"
           "无投射物的招式用 beam 在施放者与目标之间画一次性基元）、impact（命中冲击）、aura（该招式施加状态时的持续标记，缺省按 status_auras）、"
           "low（低特效模式保留的关键轮廓，绝招预警与命中数字始终保留）。基元字段：p 名称、at 锚点（caster / caster_feet / target / target_feet / point）、"
           "from（beam / bolt 起点：caster / sky）、color（type = 招式属性色，或 #rrggbb）、life 秒、delay 秒，其余按基元（见 primitives）。"
           "解析顺序：招式 vfx_profile → 同名 profile（move_id，连字符视为下划线）→ kind_defaults[kind] → type_defaults[type][类别] → fallback。",
    "primitives": {
        "ring": "扩散 / 收缩圆环：r0 r1 w squash",
        "sparks": "放射火花：n reach",
        "flash": "实心闪光：r",
        "starburst": "星形冲击：n r",
        "bolt": "折线雷击：from caster 时从施放者打到目标，from sky 时自天而降 n 道；w branches",
        "arcs": "同心弧形波：有 from 时沿施放者 → 目标推进，否则从锚点向外；n spread len",
        "orbit": "环绕物（blade 剑影 / leaf 叶 / orb 光球 / star 星）：n r spin shape",
        "converge": "向内聚焦的光线：n r0",
        "glyph": "上浮符号：g（sword arrow_up arrow_down chevrons crit shield fist eye wing heart moon zzz drop flame skull fang mark）size",
        "speedlines": "速度线：n len",
        "afterimage": "残影圈：n",
        "slash": "斩痕：n len w angle cross jaws",
        "cracks": "地裂：n len",
        "lattice": "菱形网格（麻痹 / 冰冻 / 束缚）：r",
        "spiral": "螺旋：r turns n",
        "stars": "头顶绕圈星星（畏缩 / 眩晕）：n r",
        "crit_marker": "暴击标记",
        "elemental": "属性命中符号：scale",
        "plus": "治疗十字：n",
        "dome": "六边形护罩：r",
        "barrier": "守住屏障（蜂窝六角 + 强轮廓）：r",
        "pillar": "光柱",
        "streak": "冲刺拖尾：from → at",
        "fan": "扇形射线：n spread len",
        "debris": "飞散碎片：n style（wood drops bubbles powder dirt rock）",
    },
    "travel_shapes": ["orb", "bolt", "flame", "droplet", "leaf", "needle", "blob", "clod", "rock", "ring", "wisp", "star", "fist", "crescent", "shard", "none"],
    "trails": ["line", "sparks", "smoke", "bubbles", "leaves", "dust", "ghost", "sparkle", "wind", "spiral", "none"],
    "type_defaults": {t: {"projectile": f"{t}_projectile", "melee": f"{t}_melee", "signature": f"{t}_signature"} for t in TYPES},
    "kind_defaults": {"status": "status_generic", "heal": "heal_generic", "field": "field_generic", "protect": "protect",
                      "guard": "roster_guard", "volley": "", "dash": "roster_dash"},
    "fallback": "default",
    "status_auras": {
        "speed_up": "afterimage", "attack_up": "blades", "atk_up": "blades", "crit_up": "focus", "defense_up": "guard_up", "def_up": "guard_up",
        "paralysis": "static", "sleep": "zzz", "stun": "stars", "protect": "barrier", "regen": "regen", "heal": "regen",
        "burn": "flames", "poison": "bubbles", "poisoned": "bubbles", "slow": "slow", "speed_down": "slow", "mark": "mark", "taunt": "taunt",
        "attack_down": "debuff", "defense_down": "debuff",
    },
    "profiles": profiles,
}

# Check that named profiles of a type all differ in outline
def sig(p):
    names = tuple(sorted(x["p"] for x in p["cast"])) + ("|",) + (p["travel"]["shape"],) + tuple(sorted(x["p"] for x in p["travel"].get("beam", []))) + ("|",) + tuple(sorted(x["p"] for x in p["impact"]))
    return names

seen = {}
dup = []
for k, v in profiles.items():
    if "alias_of" in v:
        continue
    key = (v["type"], sig(v))
    if key in seen:
        dup.append((k, seen[key]))
    else:
        seen[key] = k
# from_ -> from
def fix(o):
    if isinstance(o, dict):
        return {("from" if k == "from_" else k): fix(v) for k, v in o.items()}
    if isinstance(o, list):
        return [fix(x) for x in o]
    return o

data = fix(data)
def dump(o, ind=0):
    pad = "  " * ind
    if isinstance(o, dict):
        # Primitives and small objects go on one line, to be read entry by entry
        flat = json.dumps(o, ensure_ascii=False)
        if len(flat) <= 110 and not any(isinstance(v, (dict, list)) and len(json.dumps(v)) > 60 for v in o.values()):
            return flat
        items = [pad + "  " + json.dumps(k, ensure_ascii=False) + ": " + dump(v, ind + 1) for k, v in o.items()]
        return "{\n" + ",\n".join(items) + "\n" + pad + "}"
    if isinstance(o, list):
        flat = json.dumps(o, ensure_ascii=False)
        if len(flat) <= 110:
            return flat
        items = [pad + "  " + dump(v, ind + 1) for v in o]
        return "[\n" + ",\n".join(items) + "\n" + pad + "]"
    return json.dumps(o, ensure_ascii=False)

with open(OUT, "w", encoding="utf-8") as f:
    f.write(dump(data))
    f.write("\n")
print("profiles", len(profiles), "dups", dup)
