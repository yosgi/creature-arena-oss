extends RefCounted

# Shared by the egg screens: rarity colours, texts and stars, durations, local time, and the egg control.
# Rarity is never shown by colour alone. Times are stored in UTC and converted to the player's time zone only here.

const Loc := preload("res://scripts/i18n/loc.gd")

const TIER_COLORS := {
	"common": Color("5fcf6f"),
	"uncommon": Color("5d9cf0"),
	"rare": Color("a874f0"),
	"legendary": Color("f0c24f"),
	"commemorative": Color("b9c3cb"),
}

# Seconds from UTC; null uses the system time zone (the browser's on the web).
static var offset_override: Variant = null


static func tier_color(tier: String) -> Color:
	return TIER_COLORS.get(tier, Color("b9c3cb"))


static func tier_name(tier: String) -> String:
	return Loc.t("progress.egg.tier." + (tier if tier != "" else "common"))


static func tier_stars(tier: String) -> String:
	return Loc.t("progress.egg.stars." + (tier if tier != "" else "common"))


# "Rare Egg ★★★"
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


# Unix seconds to local "HH:MM".
static func local_clock(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix + local_offset_sec(), true).substr(11, 5)


# Unix seconds to local "MM-DD HH:MM".
static func local_datetime(unix: int) -> String:
	return Time.get_datetime_string_from_unix_time(unix + local_offset_sec(), true).substr(5, 11)


# Egg with its rarity colour and pattern, outlined when selected.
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
