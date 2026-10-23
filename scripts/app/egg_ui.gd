extends RefCounted

# 孵蛋界面共用：稀有度颜色 / 文字 / 星数纹样、时长与本地时间文案、蛋图形控件。
# 颜色之外总有稀有度文字 + 星数（或纹样）+ 剩余时间（色觉差异友好）。文案全部经 Loc（progress.json）。
# 存储与计算一律 UTC；只在这里换算为玩家本地时间展示（时区偏移可注入，测试用）。

const Loc := preload("res://scripts/i18n/loc.gd")

const TIER_COLORS := {
	"common": Color("5fcf6f"),
	"uncommon": Color("5d9cf0"),
	"rare": Color("a874f0"),
	"legendary": Color("f0c24f"),
	"commemorative": Color("b9c3cb"),
}

# 本地时区偏移（秒）；为 null 时读系统时区（Web 由浏览器提供）
static var offset_override: Variant = null


static func tier_color(tier: String) -> Color:
	return TIER_COLORS.get(tier, Color("b9c3cb"))


static func tier_name(tier: String) -> String:
	return Loc.t("progress.egg.tier." + (tier if tier != "" else "common"))


static func tier_stars(tier: String) -> String:
	return Loc.t("progress.egg.stars." + (tier if tier != "" else "common"))


# "稀有蛋 ★★★" / "Rare Egg ★★★"
static func egg_label(tier: String) -> String:
	return Loc.t("progress.egg.label", {"name": Loc.t("progress.egg.name", {"tier": tier_name(tier)}), "stars": tier_stars(tier)})


static func duration_text(seconds: int) -> String:
	var s: int = maxi(0, seconds)
	if s < 60:
		return Loc.t("progress.time.seconds", {"s": s})
	var minutes: int = int(ceil(float(s) / 60.0))
	var h: int = int(minutes / 60.0)
	var m: int = minutes - h * 60
	if h == 0:
		return Loc.t("progress.time.minutes", {"m": m})
	if m == 0:
		return Loc.t("progress.time.hours", {"h": h})
	return Loc.t("progress.time.hours_minutes", {"h": h, "m": m})


static func local_offset_sec() -> int:
	if offset_override != null:
		return int(offset_override)
	var tz: Dictionary = Time.get_time_zone_from_system()
	return int(tz.get("bias", 0)) * 60


# UTC Unix 秒 → 本地 "HH:MM"
static func local_clock(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix + local_offset_sec(), true).substr(11, 5)


# UTC Unix 秒 → 本地 "MM-DD HH:MM"
static func local_datetime(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix + local_offset_sec(), true).substr(5, 11)


# 蛋图形：椭圆蛋身（稀有度颜色）+ 纹样（星数 / 传说纹样 / 纪念环），被选中时描边
class EggIcon extends Control:
	var tier := "common"
	var selected := false
	var dim := false
	var wobble := 0.0          # 揭晓动画的摇晃角度（弧度）
	var crack := 0.0           # 0..1 裂纹进度
	var glow := 0.0            # 临近孵化时的柔和光晕

	func _init(p_tier: String = "common", min_size: Vector2 = Vector2(96, 120)) -> void:
		tier = p_tier
		custom_minimum_size = min_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_tier(p_tier: String) -> void:
		tier = p_tier
		queue_redraw()

	func _draw() -> void:
		var c: Color = TIER_COLORS.get(tier, Color("b9c3cb"))
		if dim:
			c = c.darkened(0.45)
		var sz := size
		var center := sz * 0.5 + Vector2(0, sz.y * 0.04)
		var rx: float = minf(sz.x * 0.42, sz.y * 0.34)
		var ry: float = minf(sz.y * 0.44, rx * 1.3)
		if glow > 0.0:
			for ring in 3:
				var radius := rx * (1.12 + float(ring) * 0.14)
				draw_arc(center, radius, 0.0, TAU, 32, Color(c, glow * (0.2 - float(ring) * 0.05)), 4.0, true)
			draw_circle(center, rx * 1.06, Color(c, glow * 0.1))
		# 深色投影让蛋在深色面板上有落点。
		draw_ellipse_shadow(center + Vector2(0, ry * 0.96), rx)
		var pts := PackedVector2Array()
		var n := 40
		for i in n:
			var a := TAU * float(i) / float(n)
			# 上窄下宽的蛋形
			var k: float = 1.0 - 0.18 * maxf(0.0, -sin(a))
			var p := Vector2(cos(a) * rx * k, sin(a) * ry)
			pts.append(center + p.rotated(wobble))
		draw_colored_polygon(pts, c)
		var sheen := PackedVector2Array()
		for i in 11:
			var a := PI * (1.08 + float(i) * 0.085)
			sheen.append(center + Vector2(cos(a) * rx * 0.65, sin(a) * ry * 0.72).rotated(wobble))
		draw_polyline(sheen, Color(1, 1, 1, 0.28 if not dim else 0.1), 5.0, true)
		var outline := pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, Color(1, 1, 1, 0.9) if selected else c.darkened(0.35), 4.0 if selected else 2.0, true)
		# 纹样：常见 1 道、珍稀 2 道、稀有 3 道横纹；传说为菱形纹；纪念蛋为圆环
		var band_col := c.lightened(0.45)
		match tier:
			"legendary":
				for i in 3:
					var y: float = center.y - ry * 0.4 + float(i) * ry * 0.4
					var dpts := PackedVector2Array([Vector2(center.x, y - 8), Vector2(center.x + 10, y), Vector2(center.x, y + 8), Vector2(center.x - 10, y)])
					draw_colored_polygon(dpts, band_col)
			"commemorative":
				draw_arc(center, rx * 0.5, 0.0, TAU, 32, band_col, 4.0, true)
			_:
				var bands: int = {"common": 1, "uncommon": 2, "rare": 3}.get(tier, 1)
				for i in bands:
					var y: float = center.y - ry * 0.2 + float(i) * ry * 0.24
					var half: float = rx * sqrt(maxf(0.0, 1.0 - pow((y - center.y) / ry, 2.0))) * 0.9
					draw_line(Vector2(center.x - half, y), Vector2(center.x + half, y), band_col, 5.0, true)
		if crack > 0.0:
			var top := center + Vector2(0, -ry * 0.9)
			var zig := PackedVector2Array([top, top + Vector2(-7, 14), top + Vector2(5, 25), top + Vector2(-4, 39), top + Vector2(8, 52)])
			var count := clampi(ceili(crack * 4.0) + 1, 2, zig.size())
			var shown := PackedVector2Array()
			for i in count:
				shown.append(zig[i])
			draw_polyline(shown, Color(0.08, 0.13, 0.14, 0.9), 3.0, true)
			if crack > 0.55:
				draw_line(zig[2], zig[2] + Vector2(19, -5) * crack, Color(0.08, 0.13, 0.14, 0.85), 2.0, true)
				draw_line(zig[3], zig[3] + Vector2(-18, 6) * crack, Color(0.08, 0.13, 0.14, 0.85), 2.0, true)

	func draw_ellipse_shadow(center: Vector2, rx: float) -> void:
		var points := PackedVector2Array()
		for i in 20:
			var a := TAU * float(i) / 20.0
			points.append(center + Vector2(cos(a) * rx * 0.85, sin(a) * rx * 0.18))
		draw_colored_polygon(points, Color(0, 0, 0, 0.22))
