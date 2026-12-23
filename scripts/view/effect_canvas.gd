extends Node2D

# The drawing surface shared by effect_layer.gd, which extends it, and its painters, which draw on it. Holds only what a painter
# needs besides the effect entry itself: the particle density and scratch buffers.

const GlyphShapes := preload("res://scripts/view/glyph_shapes.gd")

var arena_rect := Rect2(0, 0, 480, 576)
# 0.3-1.0. Fewer particles and fewer simultaneous effects in crowded fights, to protect the frame rate on slow phones.
var density := 1.0
var _wave_points := PackedVector2Array()


# Never below 2, so there is always visible feedback.
func _scaled(count: int) -> int:
	if density >= 0.999:
		return count
	return maxi(2, roundi(float(count) * clampf(density, 0.3, 1.0)))


func _draw_starburst(c: Vector2, r: float, n: int, col: Color, inner: float) -> void:
	GlyphShapes.draw_starburst(self, c, r, n, col, inner)
