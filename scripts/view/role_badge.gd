extends RefCounted

# Role badges, drawn statically on any CanvasItem and shared by HP bars, the HUD and menus.
# Every role has its own shape as well as its own colour, so the shape alone is enough for colour-blind players:
#   attacker     triangle with an aiming dot, vermilion
#   speedster    diamond with a double chevron, sky blue
#   all_rounder  circle with crossed blades, magenta
#   defender     shield with a ridge, blue-green
#   supporter    cross with a centre dot, yellow
# The colours come from the Okabe-Ito colour-blind safe palette, slightly brightened for dark backgrounds.
# Older snapshots may still carry ranged, melee, tank or support; those keep their previous look.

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


# See SHAPES. Older roles return legacy_<role>, unknown ones "dot".
static func shape(role: String) -> String:
	if SHAPES.has(role):
		return str(SHAPES[role])
	if LEGACY_COLORS.has(role):
		return "legacy_" + role
	return "dot"


# Clockwise outline around c with radius r. Older and unknown roles are circles.
static func silhouette(role: String, c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match shape(role):
		"triangle":
			# Centre of mass moved down slightly, so it looks as large as the other shapes.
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


# Call from a CanvasItem's _draw or draw signal.
static func draw(ci: CanvasItem, c: Vector2, role: String, r: float, a: float = 1.0) -> void:
	if not is_unite(role):
		_draw_legacy(ci, c, role, r, a)
		return
	var col := Color(color(role), a)
	var ink := Color(INK, a)
	var sil := silhouette(role, c, r)
	# Dark outline first, then the coloured shape.
	ci.draw_colored_polygon(_grow(sil, c, maxf(1.4, r * 0.22), r), Color(INK, 0.92 * a))
	ci.draw_colored_polygon(sil, col)
	var lw := maxf(1.1, r * 0.2)
	match role:
		"attacker":
			# Aiming dot with a short bar below it, like the fletching of an arrow.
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


# Dark disc and coloured ring with an arrow, claw marks, shield or cross. Unknown roles get a plain grey ring.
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
