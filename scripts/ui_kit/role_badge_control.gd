extends Control

# 界面用的定位徽章控件：在 Control 中按 role_badge.gd 画一个五定位（或旧职业）徽章，尺寸随 badge_radius。
# 用于队伍选择、图鉴列表与详情、蛋孵化结果；文字标签由调用方另加（UiStyle.make_role_tag），这里只画图形。
# 不拦截输入（MOUSE_FILTER_IGNORE），可直接叠在按钮上。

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
