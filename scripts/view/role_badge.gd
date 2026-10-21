extends RefCounted

# 定位徽章（v7，docs/v7_unite_contract.md 第 5 节）：五种 UNITE 定位各有不同的颜色与外形，色弱玩家仅凭外形也能区分。
#   attacker 攻击型   = 朝上三角（箭头）+ 准星点，朱橙
#   speedster 敏捷型  = 菱形 + 双折线（加速），天蓝
#   all_rounder 平衡型 = 圆形 + 交叉双剑（×），紫红
#   defender 防御型   = 盾形 + 竖脊，蓝绿
#   supporter 辅助型  = 十字形 + 中心点，黄
# 配色取自 Okabe–Ito 色盲安全色板（在深色底上略提亮）；外形之外再加深色描边，压在任何地形与血条上都清楚。
# 旧快照里的 ranged / melee / tank / support（v6 职业）仍按旧样式绘制（描边圆 + 箭 / 爪痕 / 盾 / 十字），保证回放与重连不出错。
# 纯静态绘制，不持有 Node；画面（unit_view 血条）、HUD 与界面控件（role_badge_control.gd）共用。

const ROLES: Array[String] = ["attacker", "speedster", "all_rounder", "defender", "supporter"]
const LEGACY_ROLES: Array[String] = ["ranged", "melee", "tank", "support"]

const COLORS := {
	"attacker": Color("ee7733"),
	"speedster": Color("56b4e9"),
	"all_rounder": Color("cc79a7"),
	"defender": Color("1fb58a"),
	"supporter": Color("f0e442"),
}
const SHAPES := {
	"attacker": "triangle",
	"speedster": "diamond",
	"all_rounder": "circle",
	"defender": "shield",
	"supporter": "cross",
}
const LEGACY_COLORS := {
	"ranged": Color("ffe14d"),
	"melee": Color("ff8a3d"),
	"tank": Color("4fa3ff"),
	"support": Color("6cd36c"),
}
const UNKNOWN_COLOR := Color("c4ced5")
const INK := Color(0.05, 0.07, 0.09)


static func is_unite(role: String) -> bool:
	return COLORS.has(role)


static func is_legacy(role: String) -> bool:
	return LEGACY_COLORS.has(role)


static func color(role: String) -> Color:
	if COLORS.has(role):
		return COLORS[role]
	return LEGACY_COLORS.get(role, UNKNOWN_COLOR)


# 外形名：五定位见 SHAPES；旧职业统一为描边圆（legacy_<role>）；未知定位为 "dot"
static func shape(role: String) -> String:
	if SHAPES.has(role):
		return str(SHAPES[role])
	if LEGACY_COLORS.has(role):
		return "legacy_" + role
	return "dot"


# 外形轮廓（中心 c、外接半径 r，顺时针）；旧职业与未知定位为圆
static func silhouette(role: String, c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match shape(role):
		"triangle":
			# 朝上的箭头三角：重心略下移，视觉上与其他外形等大
			pts = PackedVector2Array([c + Vector2(0, -r * 1.05), c + Vector2(r * 1.0, r * 0.78), c + Vector2(-r * 1.0, r * 0.78)])
		"diamond":
			pts = PackedVector2Array([c + Vector2(0, -r * 1.08), c + Vector2(r * 1.0, 0), c + Vector2(0, r * 1.08), c + Vector2(-r * 1.0, 0)])
		"shield":
			pts = PackedVector2Array([c + Vector2(-r * 0.88, -r * 0.86), c + Vector2(r * 0.88, -r * 0.86), c + Vector2(r * 0.88, r * 0.05),
				c + Vector2(r * 0.45, r * 0.68), c + Vector2(0, r * 1.0), c + Vector2(-r * 0.45, r * 0.68), c + Vector2(-r * 0.88, r * 0.05)])
		"cross":
			var w := r * 0.4
			pts = PackedVector2Array([c + Vector2(-w, -r), c + Vector2(w, -r), c + Vector2(w, -w), c + Vector2(r, -w), c + Vector2(r, w),
				c + Vector2(w, w), c + Vector2(w, r), c + Vector2(-w, r), c + Vector2(-w, w), c + Vector2(-r, w), c + Vector2(-r, -w), c + Vector2(-w, -w)])
		_:
			for k in 20:
				var ang := TAU * float(k) / 20.0
				pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	return pts


static func _grow(pts: PackedVector2Array, c: Vector2, by: float, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var k := (r + by) / maxf(0.01, r)
	for p in pts:
		out.append(c + (p - c) * k)
	return out


# 画一个徽章：中心 c、半径 r、整体透明度 a。任意 CanvasItem 的 _draw / draw 信号回调内调用。
static func draw(ci: CanvasItem, c: Vector2, role: String, r: float, a: float = 1.0) -> void:
	if not is_unite(role):
		_draw_legacy(ci, c, role, r, a)
		return
	var col := Color(color(role), a)
	var ink := Color(INK, a)
	var sil := silhouette(role, c, r)
	# 深色描边（外扩）+ 彩色外形
	ci.draw_colored_polygon(_grow(sil, c, maxf(1.4, r * 0.22), r), Color(INK, 0.92 * a))
	ci.draw_colored_polygon(sil, col)
	var lw := maxf(1.1, r * 0.2)
	match role:
		"attacker":
			# 准星：中心点 + 下方短横（像箭头的尾羽）
			ci.draw_circle(c + Vector2(0, r * 0.22), maxf(1.0, r * 0.2), ink)
		"speedster":
			for k in 2:
				var dx := (float(k) - 0.5) * r * 0.5
				ci.draw_polyline(PackedVector2Array([c + Vector2(dx - r * 0.2, -r * 0.38), c + Vector2(dx + r * 0.16, 0), c + Vector2(dx - r * 0.2, r * 0.38)]), ink, lw)
		"all_rounder":
			ci.draw_line(c + Vector2(-r * 0.48, -r * 0.48), c + Vector2(r * 0.48, r * 0.48), ink, lw)
			ci.draw_line(c + Vector2(r * 0.48, -r * 0.48), c + Vector2(-r * 0.48, r * 0.48), ink, lw)
		"defender":
			ci.draw_line(c + Vector2(0, -r * 0.55), c + Vector2(0, r * 0.62), ink, lw)
		"supporter":
			ci.draw_circle(c, maxf(1.0, r * 0.18), ink)


# 旧职业徽章（v6）：深色底圆 + 职业色描边圆 + 箭 / 爪痕 / 盾 / 十字；未知定位只画底圆与灰圈
static func _draw_legacy(ci: CanvasItem, c: Vector2, role: String, r: float, a: float) -> void:
	var col := Color(color(role), a)
	ci.draw_circle(c, r + 1.5, Color(INK, 0.85 * a))
	ci.draw_arc(c, r, 0.0, TAU, 20, col, 1.6, true)
	var lw := maxf(1.2, r * 0.26)
	match role:
		"ranged":
			ci.draw_line(c + Vector2(-r * 0.55, r * 0.55), c + Vector2(r * 0.5, -r * 0.5), col, lw)
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(r * 0.65, -r * 0.65), c + Vector2(r * 0.05, -r * 0.5), c + Vector2(r * 0.5, -r * 0.05)]), col)
		"melee":
			for k in 3:
				var dx := (float(k) - 1.0) * r * 0.38
				ci.draw_line(c + Vector2(dx - r * 0.25, -r * 0.55), c + Vector2(dx + r * 0.25, r * 0.55), col, lw)
		"tank":
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-r * 0.5, -r * 0.55), c + Vector2(r * 0.5, -r * 0.55), c + Vector2(r * 0.5, 0.0), c + Vector2(0, r * 0.65), c + Vector2(-r * 0.5, 0.0)]), col)
		"support":
			ci.draw_line(c + Vector2(-r * 0.55, 0), c + Vector2(r * 0.55, 0), col, lw * 1.3)
			ci.draw_line(c + Vector2(0, -r * 0.55), c + Vector2(0, r * 0.55), col, lw * 1.3)
