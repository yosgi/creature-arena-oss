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
# Same procedural shell used by the player's Evo Expedition game. The local tier
# names map to its C/B/A/S shapes; a commemorative egg uses the pearl shell.
const ExpeditionEgg := preload("res://scripts/app/expedition_egg_view.gd")

class EggIcon extends ExpeditionEgg:
	var selected := false:
		set(value):
			selected = value
			queue_redraw()
	var wobble := 0.0:
		set(value):
			wobble = value
			rock_angle = value

	func _init(p_tier: String = "common", min_size: Vector2 = Vector2(96, 120)) -> void:
		custom_minimum_size = min_size
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_tier(p_tier)

	func set_tier(p_tier: String) -> void:
		tier = {"common": "C", "uncommon": "B", "rare": "A", "legendary": "S", "commemorative": "S"}.get(p_tier, "C")

	func _draw() -> void:
		super._draw()
		if selected:
			var c := size * 0.5
			draw_arc(c, minf(size.x * 0.49, size.y * 0.42), 0.0, TAU, 48, Color(1.0, 0.85, 0.36, 0.95), 4.0, true)
