extends Control

# A role badge as a Control, sized by badge_radius. Draws only the shape (role_badge.gd); callers add their own label.
# Ignores input, so it can sit on top of buttons.

const RoleBadge := preload("res://scripts/view/role_badge.gd")

var role := ""
var badge_radius := 14.0
var alpha := 1.0


func _init(p_role: String = "", p_radius: float = 14.0) -> void:
	role = p_role
	badge_radius = p_radius
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_update_min_size()


func set_role(p_role: String) -> void:
	if p_role == role:
		return
	role = p_role
	queue_redraw()


func set_badge_radius(r: float) -> void:
	badge_radius = r
	_update_min_size()
	queue_redraw()


func _update_min_size() -> void:
	var side := ceilf(badge_radius * 2.0 + badge_radius * 0.6)
	custom_minimum_size = Vector2(side, side)


func _draw() -> void:
	if role == "":
		return
	RoleBadge.draw(self, size * 0.5, role, badge_radius, alpha)
