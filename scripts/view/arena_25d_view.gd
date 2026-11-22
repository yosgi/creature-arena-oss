extends SubViewportContainer

# Opt-in 2.5D experiment. The simulation remains in its original XY plane;
# only this view projects those positions onto an XZ floor.
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const WORLD_SCALE := 0.019
const FLOOR_SIZE := Vector2(9.4, 11.2)
const CAMERA_OFFSETS := [Vector3(0.0, 9.4, 12.4), Vector3(7.0, 10.5, 13.5)]
const TYPE_COLORS := {
	"fire": Color("ff8b45"), "water": Color("52c7ff"), "electric": Color("ffdc54"),
	"grass": Color("85df7e"), "ice": Color("a9f5ff"), "psychic": Color("db91ff"),
	"dark": Color("8a7ab5"), "ghost": Color("b198e3"), "poison": Color("c991df"),
	"ground": Color("e9ad6b"), "rock": Color("e8c998"), "fighting": Color("ff8d79"),
}

var sim = null
var sprites = null
var world: Node3D
var camera: Camera3D
var _viewport: SubViewport
var _units: Dictionary = {}
var _projectiles: Dictionary = {}
var _bursts: Array = []
var _shadow_texture: Texture2D
var _camera_focus := Vector3.ZERO
var _camera_override := Vector3.ZERO
var _camera_override_left := 0.0
var _signature_target := Vector3.ZERO
var _signature_charge_left := 0.0
var _camera_zoom := 1.0
var _camera_zoom_target := 1.0
var _camera_hold := 0.0
var _angle := 0


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_viewport = SubViewport.new()
	_viewport.name = "Arena3DViewport"
	_viewport.size = Vector2i(720, 830)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_viewport)
	world = Node3D.new()
	world.name = "Arena3D"
	_viewport.add_child(world)
	_build_stage()
	camera = Camera3D.new()
	camera.name = "DuelCamera"
	camera.fov = 50.0
	camera.current = true
	camera.position = CAMERA_OFFSETS[0]
	world.add_child(camera)
	camera.look_at(Vector3.ZERO)


func setup(p_sim, p_sprites) -> void:
	sim = p_sim
	sprites = p_sprites
	_camera_focus = Vector3.ZERO
	_camera_override_left = 0.0
	_signature_charge_left = 0.0
	_camera_zoom = 1.0
	_camera_zoom_target = 1.0
	_camera_hold = 0.0
	for entry in _units.values():
		(entry["pivot"] as Node).queue_free()
	_units.clear()
	for node in _projectiles.values():
		(node as Node).queue_free()
	_projectiles.clear()
	for burst in _bursts:
		(burst["node"] as Node).queue_free()
	_bursts.clear()
	if is_inside_tree():
		_sync_units(1.0)


func set_alt_angle(on: bool) -> void:
	_angle = 1 if on else 0


func is_alt_angle() -> bool:
	return _angle == 1


func world_point(p: Vector2, height: float = 0.0) -> Vector3:
	return Vector3((p.x - 240.0) * WORLD_SCALE, height, (p.y - 288.0) * WORLD_SCALE)


func handle_event(ev: Dictionary) -> void:
	if sim == null:
		return
	var kind := str(ev.get("type", ""))
	var move: Dictionary = sim.config.move(str(ev.get("move_id", "")))
	var col: Color = TYPE_COLORS.get(str(move.get("type", "normal")), Color("f6dd9e"))
	match kind:
		"attack_started", "skill_used":
			var attacker = sim.units.get(str(ev.get("unit_id", "")))
			if attacker != null:
				_spawn_burst(world_point(attacker.position, 0.75), col, 0.35, "orb")
		"damage", "protect_blocked":
			var target = sim.units.get(str(ev.get("target_id", ev.get("unit_id", ""))))
			if target != null:
				_spawn_burst(world_point(target.position, 0.85), col, 0.48, "orb")
				_spawn_burst(world_point(target.position, 0.06), col, 0.58, "ring")
				if _signature_charge_left <= 0.0 and _camera_hold < 0.25:
					_camera_override = world_point(target.position)
					_camera_override_left = 0.18
					_camera_zoom_target = 0.91
					_camera_hold = 0.18
		"signature_telegraph":
			var point: Vector2 = ev.get("center", Vector2(240, 288))
			_spawn_burst(world_point(point, 0.07), col, maxf(0.55, float(ev.get("windup", 1.0))), "telegraph")
			var caster = sim.units.get(str(ev.get("unit_id", "")))
			_camera_override = world_point(caster.position if caster != null else point)
			_signature_target = world_point(point)
			_signature_charge_left = float(ev.get("windup", 1.0))
			_camera_override_left = maxf(0.25, _signature_charge_left * 0.4)
			_camera_zoom_target = 0.83
			_camera_hold = maxf(_camera_hold, float(ev.get("windup", 1.0)))
		"signature_resolved", "ultimate_pulse":
			var impact := _event_point(ev)
			for offset in [Vector3(-0.5, 0, -0.35), Vector3(0.5, 0, -0.35),
				Vector3(-0.5, 0, 0.35), Vector3(0.5, 0, 0.35)]:
				_spawn_burst(world_point(impact, 2.0) + offset, col, 0.58, "beam")
			_spawn_burst(world_point(impact, 0.08), col, 0.68, "ring")
			_spawn_burst(world_point(impact, 0.85), Color.WHITE, 0.32, "orb")
			_camera_override = world_point(impact)
			_signature_charge_left = 0.0
			_camera_override_left = 0.5
			_camera_zoom_target = 0.72
			_camera_hold = 0.42
		"signature_cancelled":
			_camera_override_left = 0.0
			_signature_charge_left = 0.0
			_camera_hold = 0.0


func _event_point(ev: Dictionary) -> Vector2:
	if ev.get("center") is Vector2:
		return ev["center"]
	var id := str(ev.get("telegraph_id", ""))
	for tele in sim.telegraphs:
		if str(tele.get("id", "")) == id:
			return tele.get("center", Vector2(240, 288))
	var target = sim.get_active_unit("opponent")
	return target.position if target != null else Vector2(240, 288)


func _process(delta: float) -> void:
	if sim == null or world == null:
		return
	_sync_units(delta)
	_sync_projectiles()
	_tick_bursts(delta)
	_tick_camera(delta)


func _sync_units(delta: float) -> void:
	var live := {}
	for u in sim.units.values():
		if not u.is_on_field() or not u.is_alive():
			continue
		live[u.id] = true
		if not _units.has(u.id):
			_units[u.id] = _make_unit(u)
		var entry: Dictionary = _units[u.id]
		var pivot: Node3D = entry["pivot"]
		var at := world_point(u.position)
		pivot.position = pivot.position.lerp(at, 1.0 - exp(-18.0 * delta))
		var sprite: Sprite3D = entry["sprite"]
		var animation := "attack" if u.state in ["attacking", "channeling"] else "hurt" if u.state == "hurt" else "walk" if u.velocity.length() > 22.0 else "idle"
		if animation != str(entry["animation"]):
			entry["animation"] = animation
			entry["age"] = 0.0
		entry["age"] = float(entry["age"]) + delta
		var anim = entry["set"].get_anim(animation)
		if anim != null:
			sprite.texture = anim.get_frame(_view_direction(u.facing), float(entry["age"]), anim.loop)
		if sprite.texture != null:
			sprite.position.y = float(sprite.texture.get_height()) * sprite.pixel_size * 0.48 * u.visual_scale
		sprite.scale = Vector3.ONE * u.visual_scale
		sprite.modulate = Color("b0c6d3") if u.state == "hurt" else Color.WHITE
		(entry["shadow"] as Node3D).scale = Vector3.ONE * clampf(u.visual_scale, 0.9, 1.5)
	for id in _units.keys():
		if not live.has(id):
			(_units[id]["pivot"] as Node).queue_free()
			_units.erase(id)


func _view_direction(facing: Vector2) -> int:
	var v := Vector3(facing.x, 0, facing.y)
	var basis := camera.global_transform.basis
	return SpriteLibrary.dir_index(Vector2(v.dot(basis.x), -v.dot(basis.y)))


func _make_unit(u) -> Dictionary:
	var pivot := Node3D.new()
	pivot.name = u.id
	pivot.position = world_point(u.position)
	world.add_child(pivot)
	var sprite := Sprite3D.new()
	sprite.name = "Billboard"
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.pixel_size = 0.027
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.shaded = false
	sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(sprite)
	var shadow := MeshInstance3D.new()
	shadow.name = "GroundShadow"
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(1.3, 0.9)
	shadow.mesh = mesh
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = _shadow_texture
	material.albedo_color = Color(0.02, 0.04, 0.07, 0.58)
	shadow.material_override = material
	shadow.position.y = 0.025
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(shadow)
	var creature: Dictionary = sim.config.creature(u.creature_id)
	var sprite_dir := str(creature.get("sprite_dir", ""))
	for stage in (creature.get("evolution", {}) as Dictionary).get("stages", []):
		if stage is Dictionary and int(stage.get("stage", 1)) == u.evolution_stage and str(stage.get("sprite_dir", "")) != "":
			sprite_dir = str(stage["sprite_dir"])
	var color := Color.from_string(str(creature.get("placeholder_color", "")), SpriteLibrary.DEFAULT_COLOR)
	return {"pivot": pivot, "sprite": sprite, "shadow": shadow,
		"set": sprites.get_sprite_set(sprite_dir, color), "animation": "", "age": 0.0}


func _sync_projectiles() -> void:
	var live := {}
	for proj in sim.projectiles:
		var id := str(proj.get("id", ""))
		live[id] = true
		if not _projectiles.has(id):
			var move: Dictionary = sim.config.move(str(proj.get("move_id", "")))
			var col: Color = TYPE_COLORS.get(str(move.get("type", "normal")), Color("f6dd9e"))
			var mesh := SphereMesh.new()
			mesh.radius = 0.2
			mesh.height = 0.4
			var orb := MeshInstance3D.new()
			orb.mesh = mesh
			orb.material_override = _glow_material(col, 0.94)
			world.add_child(orb)
			_projectiles[id] = orb
		(_projectiles[id] as Node3D).position = world_point(proj.get("position", Vector2(240, 288)), 0.95)
	for id in _projectiles.keys():
		if not live.has(id):
			(_projectiles[id] as Node).queue_free()
			_projectiles.erase(id)


func _spawn_burst(at: Vector3, col: Color, life: float, kind: String) -> void:
	var node := MeshInstance3D.new()
	var mat := _glow_material(col, 0.82)
	match kind:
		"ring", "telegraph":
			var torus := TorusMesh.new()
			torus.inner_radius = 0.54 if kind == "ring" else 0.95
			torus.outer_radius = 0.61 if kind == "ring" else 1.01
			torus.rings = 28
			node.mesh = torus
		"beam":
			var beam := CylinderMesh.new()
			beam.top_radius = 0.1
			beam.bottom_radius = 0.22
			beam.height = 5.0
			node.mesh = beam
			mat.emission_enabled = false
		_:
			var orb := SphereMesh.new()
			orb.radius = 0.35
			orb.height = 0.7
			node.mesh = orb
	node.material_override = mat
	node.position = at
	world.add_child(node)
	_bursts.append({"node": node, "mat": mat, "color": col, "life": life, "left": life, "kind": kind})
	if _bursts.size() > 30:
		(_bursts.pop_front()["node"] as Node).queue_free()


func _tick_bursts(delta: float) -> void:
	for i in range(_bursts.size() - 1, -1, -1):
		var b: Dictionary = _bursts[i]
		b["left"] = float(b["left"]) - delta
		if float(b["left"]) <= 0.0:
			(b["node"] as Node).queue_free()
			_bursts.remove_at(i)
			continue
		var progress := 1.0 - float(b["left"]) / float(b["life"])
		var mesh: MeshInstance3D = b["node"]
		match str(b["kind"]):
			"ring":
				mesh.scale = Vector3.ONE * lerpf(0.8, 2.4, progress)
			"telegraph":
				mesh.scale = Vector3.ONE * (1.0 + 0.12 * sin(progress * TAU * 3.0))
			"beam":
				mesh.scale = Vector3(lerpf(0.9, 1.4, progress), 1.0, lerpf(0.9, 1.4, progress))
			_:
				mesh.scale = Vector3.ONE * lerpf(0.4, 1.5, progress)
		var col: Color = b["color"]
		var alpha := 0.53 if str(b["kind"]) == "beam" else 0.8
		(b["mat"] as StandardMaterial3D).albedo_color = Color(col, alpha * (1.0 - progress))


func _tick_camera(delta: float) -> void:
	var a = sim.get_active_unit("player")
	var b = sim.get_active_unit("opponent")
	var midpoint := Vector3.ZERO
	if a != null and b != null:
		midpoint = world_point((a.position + b.position) * 0.5)
	_camera_override_left = maxf(0.0, _camera_override_left - delta)
	_signature_charge_left = maxf(0.0, _signature_charge_left - delta)
	_camera_hold = maxf(0.0, _camera_hold - delta)
	if _camera_hold <= 0.0:
		_camera_zoom_target = 1.0
	var target := _camera_override if _camera_override_left > 0.0 else _signature_target if _signature_charge_left > 0.0 else midpoint
	_camera_focus = _camera_focus.lerp(target, 1.0 - exp(-3.8 * delta))
	_camera_zoom = lerpf(_camera_zoom, _camera_zoom_target, 1.0 - exp(-5.5 * delta))
	var offset: Vector3 = CAMERA_OFFSETS[_angle]
	camera.position = camera.position.lerp(_camera_focus + offset * _camera_zoom, 1.0 - exp(-4.6 * delta))
	camera.look_at(_camera_focus + Vector3(0, -0.6, 0))


func _build_stage() -> void:
	_shadow_texture = _radial_texture()
	var env := WorldEnvironment.new()
	var setting := Environment.new()
	setting.background_mode = Environment.BG_COLOR
	setting.background_color = Color("12232f")
	setting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	setting.ambient_light_color = Color("a8c9dd")
	setting.ambient_light_energy = 0.8
	env.environment = setting
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = false
	world.add_child(sun)
	var bed := BoxMesh.new()
	bed.size = Vector3(FLOOR_SIZE.x + 0.65, 0.38, FLOOR_SIZE.y + 0.65)
	_add_mesh(bed, Vector3(0, -0.22, 0), Color("344b55"))
	var floor := PlaneMesh.new()
	floor.size = FLOOR_SIZE
	var top := _add_mesh(floor, Vector3.ZERO, Color.WHITE)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _floor_texture()
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.roughness = 1.0
	top.material_override = mat
	for x in [-FLOOR_SIZE.x * 0.5, FLOOR_SIZE.x * 0.5]:
		var rail := BoxMesh.new()
		rail.size = Vector3(0.12, 0.22, FLOOR_SIZE.y + 0.25)
		_add_mesh(rail, Vector3(x, 0.08, 0), Color("d5b477"))
	for z in [-FLOOR_SIZE.y * 0.5, FLOOR_SIZE.y * 0.5]:
		var rail := BoxMesh.new()
		rail.size = Vector3(FLOOR_SIZE.x + 0.25, 0.22, 0.12)
		_add_mesh(rail, Vector3(0, 0.08, z), Color("d5b477"))
	for x in [-FLOOR_SIZE.x * 0.5, FLOOR_SIZE.x * 0.5]:
		for z in [-FLOOR_SIZE.y * 0.5, FLOOR_SIZE.y * 0.5]:
			var post := CylinderMesh.new()
			post.top_radius = 0.18
			post.bottom_radius = 0.25
			post.height = 0.7
			_add_mesh(post, Vector3(x, 0.38, z), Color("eedaa8"))


func _add_mesh(mesh: Mesh, at: Vector3, col: Color) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = col
	material.roughness = 0.9
	node.material_override = material
	world.add_child(node)
	return node


func _glow_material(col: Color, alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(col, alpha)
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 1.6
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _floor_texture() -> Texture2D:
	var image := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var tile := (int(x / 32) + int(y / 32)) % 2
			var col := Color("bcac83") if tile == 0 else Color("b3a37d")
			if x % 32 == 0 or y % 32 == 0:
				col = Color("746e5e")
			elif (x * 17 + y * 31) % 149 == 0:
				col = col.lightened(0.17)
			image.set_pixel(x, y, col)
	return ImageTexture.create_from_image(image)


func _radial_texture() -> Texture2D:
	var image := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var r := Vector2(x - 31.5, y - 31.5).length() / 32.0
			image.set_pixel(x, y, Color(1, 1, 1, pow(maxf(0.0, 1.0 - r), 1.6)))
	return ImageTexture.create_from_image(image)
