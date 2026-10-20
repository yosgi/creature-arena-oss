extends SceneTree

# 战场画面测试（v3）：godot --headless --path . -s res://tests/test_view_arena.gd
# 覆盖：布局与坐标换算（含 opponent 视角翻转、互逆）；两种视角下木桶与伙伴的屏幕坐标；
# mock 驱动整场（伙伴入场 / 技能 / 退场、进化、木桶预警 → 落地 → 受击 → 破坏、状态、场地技能、自动绝招、
# 非追踪投射物、绝招预警 / 结算 / 取消、护盾、换人；两种视角 × 素材/占位 × 本地/远程）；
# v3 事件的画面状态（进化阶段与光环、木桶生命周期与奖励飘字、伙伴徽章、状态图标、自动绝招倒计时与同一套预警）；
# 瞄准预览（绝招形状与契约结算一致、伙伴 / 进化预览）；远程插值与外推；切换语言后飘字变化、画面状态不变；
# 2v2（契约 v4）：A / B 队观察者的视角翻转（本队在下方）、自己 / 队友 / 敌队配色分组、伙伴入场点按队伍方向、特效密度降级、
# 4 主战 + 2 伙伴挤在一起时头顶 / 脚下标签互不重叠（他人倒计时简化为秒数）、2v2 mock 自动对战；全程零 error/warning。
# 每帧先手动推进 sim 与画面（固定 dt，可复现），再 await 一帧让 _draw 真正执行。

const ArenaView := preload("res://scripts/view/arena_view.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const MockSim := preload("res://tests/view_mock_sim.gd")
const UiMock := preload("res://tests/ui_mock_sim.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const TeamView := preload("res://scripts/ui/team_view.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")

const DT := 1.0 / 30.0


class CaptureLogger extends Logger:
	var lines: Array[String] = []
	var mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		mutex.lock()
		lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
		mutex.unlock()

	func _log_message(message: String, error: bool) -> void:
		if error:
			mutex.lock()
			lines.append(message)
			mutex.unlock()


var failures: Array[String] = []
var checks := 0
var logger := CaptureLogger.new()
var draw_count := 0


func _initialize() -> void:
	OS.add_logger(logger)
	# 应用 agent 维护的 content key 可能尚未齐全：关闭缺 key 告警（battle.* 的完整性由 test_ui_hud 单独校验）
	Loc.warn_missing = false
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	_test_layout()
	_test_flip_mapping()
	await _test_barrel_partner_coords()
	await _run_battle(false, true, "player", false)
	await _run_battle(true, false, "opponent", false)
	await _run_battle(false, true, "opponent", true)
	await _test_v3_events()
	await _test_auto_signature()
	await _test_aim_preview_shapes()
	await _test_remote_interpolation()
	await _test_locale_switch()
	await _test_2v2_flip_and_colors()
	await _test_2v2_label_avoidance()
	await _test_2v2_battle()
	Loc.set_locale("en")
	OS.remove_logger(logger)
	_check(draw_count > 100, "unit layer actually drawn (%d)" % draw_count)
	_check(logger.lines.is_empty(), "no engine errors/warnings: %s" % [logger.lines])
	if failures.is_empty():
		print("test_view_arena: OK (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: " + f)
		print("test_view_arena: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failures.append(msg)


func _make_view(sim, lib = null) -> Node2D:
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.setup(sim, lib if lib != null else SpriteLibrary.new())
	# 固定 dt 手动推进，关闭节点自带的 _process（headless 下真实帧间隔不可控）
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.get_node("World/Units").draw.connect(func() -> void: draw_count += 1)
	return view


func _tick_view(view: Node2D, dt: float) -> void:
	view._process(dt)
	view.get_terrain_renderer()._process(dt)
	view.get_effect_layer()._process(dt)
	view.get_pixel_effect_layer()._process(dt)


func _pump(sim, view: Node2D, frames: int = 1) -> void:
	for i in frames:
		sim.advance(DT)
		for ev in sim.drain_events():
			view.handle_event(ev)
		_tick_view(view, DT)


func _drain(sim, view: Node2D) -> void:
	for ev in sim.drain_events():
		view.handle_event(ev)


func _test_layout() -> void:
	var view := _make_view(MockSim.new())
	# 宽受限：720×1000 → 缩放 1.5，纵向居中
	view.set_field_rect(Rect2(0, 100, 720, 1000))
	_check(is_equal_approx(view.view_scale, 1.5), "scale 1.5 got %f" % view.view_scale)
	var p0: Vector2 = view.world_to_screen(Vector2.ZERO)
	var p1: Vector2 = view.world_to_screen(Vector2(480, 576))
	_check(p0.is_equal_approx(Vector2(0, 100 + (1000 - 864) * 0.5)), "top-left maps %s" % p0)
	_check(p1.is_equal_approx(Vector2(720, 100 + (1000 - 864) * 0.5 + 864)), "bottom-right maps %s" % p1)
	# 高受限：720×576 → 缩放 1.0，横向居中
	view.set_field_rect(Rect2(0, 0, 720, 576))
	_check(view.world_to_screen(Vector2(240, 288)).is_equal_approx(Vector2(360, 288)), "center maps when height-limited")
	_check(view.screen_to_world(view.world_to_screen(Vector2(33, 77))).is_equal_approx(Vector2(33, 77)), "screen_to_world inverse")
	# v3：地形不再有障碍物
	_check(not "obstacles" in view.get_terrain_renderer(), "terrain renderer has no obstacles")
	view.free()


func _test_flip_mapping() -> void:
	var sim = MockSim.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var ar: Rect2 = view.get_arena_screen_rect()
	view.set_viewer_side("opponent")
	_check(view.is_flipped(), "flipped after set_viewer_side(opponent)")
	# 旋转 180°：世界左上 → 屏幕右下；中心不动；player 出生点（下方）显示在上方
	_check(view.world_to_screen(Vector2.ZERO).is_equal_approx(ar.end), "flip: world origin -> arena bottom-right (%s vs %s)" % [view.world_to_screen(Vector2.ZERO), ar.end])
	_check(view.world_to_screen(Vector2(480, 576)).is_equal_approx(ar.position), "flip: world far corner -> arena top-left")
	_check(view.world_to_screen(Vector2(240, 288)).is_equal_approx(ar.get_center()), "flip: center fixed")
	_check(view.world_to_screen(Vector2(240, 470)).y < ar.get_center().y, "flip: player spawn shown in upper half")
	_check(view.world_to_screen(Vector2(240, 106)).y > ar.get_center().y, "flip: opponent spawn shown in lower half")
	for p: Vector2 in [Vector2(0, 0), Vector2(33, 77), Vector2(480, 576), Vector2(401.5, 12.25)]:
		_check(view.screen_to_world(view.world_to_screen(p)).distance_to(p) < 0.001, "flip: world->screen->world %s" % p)
	for s: Vector2 in [Vector2(10, 300), Vector2(360, 585), Vector2(700, 950)]:
		_check(view.world_to_screen(view.screen_to_world(s)).distance_to(s) < 0.001, "flip: screen->world->screen %s" % s)
	var s0 := Vector2(500, 400)
	var expect: Vector2 = Vector2(480, 576) - (s0 - ar.position) / view.view_scale
	_check(view.screen_to_world(s0).is_equal_approx(expect), "flip: explicit formula")
	_tick_view(view, DT)
	var ou = sim.get_active_unit("opponent")
	var ov = view.get_unit_view(ou.id)
	_check(ov != null and ov.position.is_equal_approx(Vector2(480, 576) - ou.position), "flip: unit display position rotated")
	_check(ov != null and ov.dir == SpriteLibrary.dir_index(-ou.facing), "flip: unit facing rotated (dir %d)" % (ov.dir if ov != null else -1))
	_check(view.get_unit_display_position(ou.id).is_equal_approx(ou.position), "flip: display position reported in world coords")
	view.set_viewer_side("player")
	_check(not view.is_flipped() and view.world_to_screen(Vector2.ZERO).is_equal_approx(ar.position), "unflip restores mapping")
	_check(ov.position.is_equal_approx(ou.position), "unflip restores unit display position")
	view.free()


# 两种视角下木桶与伙伴的屏幕坐标：与 world_to_screen 一致，并符合显式翻转公式
func _test_barrel_partner_coords() -> void:
	for viewer: String in ["player", "opponent"]:
		var sim = UiMock.new()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		view.set_viewer_side(viewer)
		var ar: Rect2 = view.get_arena_screen_rect()
		var k: float = view.view_scale
		var bpos := Vector2(100, 200)
		var b: Dictionary = sim.spawn_barrel(bpos)
		sim.summon_partner("player", "player_1")
		sim.summon_partner("opponent", "opponent_2")
		_drain(sim, view)
		_tick_view(view, DT)
		var tag := "coords viewer=%s" % viewer
		var bs = view.get_barrel_screen_position(str(b["id"]))
		_check(bs is Vector2, tag + ": barrel shown during warning")
		if bs is Vector2:
			var expect_b: Vector2 = ar.position + ((Vector2(480, 576) - bpos) if viewer == "opponent" else bpos) * k
			_check((bs as Vector2).distance_to(expect_b) < 0.01, tag + ": barrel screen %s expect %s" % [bs, expect_b])
			_check((bs as Vector2).distance_to(view.world_to_screen(bpos)) < 0.01, tag + ": barrel = world_to_screen")
		for side: String in ["player", "opponent"]:
			var pu = sim.get_partner_unit(side)
			_check(pu != null, tag + ": %s partner summoned" % side)
			if pu == null:
				continue
			var pv = view.get_unit_view(pu.id)
			_check(pv != null and pv.is_partner, tag + ": %s partner view flagged" % side)
			var ps: Vector2 = view.get_unit_screen_position(pu.id)
			var expect_p: Vector2 = ar.position + ((Vector2(480, 576) - pu.position) if viewer == "opponent" else pu.position) * k
			_check(ps.distance_to(expect_p) < 0.01, tag + ": %s partner screen %s expect %s" % [side, ps, expect_p])
			# 本方伙伴永远在屏幕下半部，对方伙伴在上半部
			var own := side == viewer
			_check((ps.y > ar.get_center().y) == own, tag + ": %s partner on %s half" % [side, "lower" if own else "upper"])
		# 屏幕 → 世界换算回到木桶位置（HUD 落点判定依赖）
		_check(view.screen_to_world(view.world_to_screen(bpos)).distance_to(bpos) < 0.001, tag + ": barrel inverse mapping")
		await process_frame
		view.free()


func _run_battle(placeholders: bool, use_atlas: bool, viewer: String, remote: bool) -> void:
	var tag := "placeholders=%s atlas=%s viewer=%s remote=%s" % [placeholders, use_atlas, viewer, remote]
	var lib := SpriteLibrary.new()
	lib.force_placeholders = placeholders
	var sim = MockSim.new()
	sim.damage_scale = 0.3
	var view: Node2D = ArenaView.new()
	root.add_child(view)
	view.get_terrain_renderer().use_atlas = use_atlas
	view.setup(sim, lib)
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.get_node("World/Units").draw.connect(func() -> void: draw_count += 1)
	view.set_viewer_side(viewer)
	view.set_remote_mode(remote)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	var seen: Dictionary = {}
	var saw := {"texts": false, "effects": false, "pixel_fx": false, "grass": false, "faint": false, "telegraph": false,
		"shake": false, "flash": false, "shield": false, "projectile": false, "barrel_warning": false, "barrel_landed": false,
		"partner_view": false, "evolved_view": false, "status_icons": false, "auto_countdown": false, "debris": false, "pillars": false,
		"auto_card": false}
	var flip_dir_ok := true
	var forced_faint := false
	for frame in 640:
		sim.advance(DT)
		for ev in sim.drain_events():
			seen[str(ev["type"])] = true
			if str(ev["type"]) == "card_played" and bool(ev.get("auto", false)):
				saw["auto_card"] = true
			view.handle_event(ev)
		_tick_view(view, DT)
		if frame % 3 == 0:
			await process_frame
		if view.floating_text_count() > 0:
			saw["texts"] = true
		if view.get_effect_layer().effect_count() > 0:
			saw["effects"] = true
			if view.get_effect_layer().has_kind(EffectLayer.Kind.DEBRIS):
				saw["debris"] = true
		if view.get_pixel_effect_layer().effect_count() > 0:
			saw["pixel_fx"] = true
			if view.get_pixel_effect_layer().has_kind(EffectLayer.Kind.PILLARS):
				saw["pillars"] = true
		if view.get_terrain_renderer().get_terrain() == "grass":
			saw["grass"] = true
		if not view.get_telegraph_ids().is_empty():
			saw["telegraph"] = true
		if view.get_shake_strength() > 0.0:
			saw["shake"] = true
		if view.get_flash_alpha() > 0.0:
			saw["flash"] = true
		for bid in view.get_barrel_ids():
			var st: Dictionary = view.get_barrel_state(str(bid))
			saw["barrel_" + str(st.get("state", ""))] = true
		if not sim.projectiles.is_empty():
			saw["projectile"] = true
			var p: Dictionary = sim.projectiles[0]
			var dp = view.get_projectile_display_position(str(p["id"]))
			_check(dp is Vector2, "%s: projectile display position" % tag)
		for side: String in ["player", "opponent"]:
			if view.get_auto_countdown(str(sim.active[side])) > 0.0:
				saw["auto_countdown"] = true
		for uid in sim.units:
			var u = sim.units[uid]
			var v = view.get_unit_view(uid)
			if v == null:
				continue
			if v.faint_time >= 0.0 and v.visible:
				saw["faint"] = true
			if v.shield_left > 0.0 and v.visible:
				saw["shield"] = true
			if v.is_partner and v.visible:
				saw["partner_view"] = true
			if v.evolution_stage > 1:
				saw["evolved_view"] = true
			if not v.statuses.is_empty() and v.visible:
				saw["status_icons"] = true
			if u.is_on_field() and u.facing.length() > 0.1 and v.dir != SpriteLibrary.dir_index(-u.facing if viewer == "opponent" else u.facing):
				flip_dir_ok = false
			# 伙伴与主战显示位置跟随 sim（远程模式下允许插值滞后）
			if u.is_on_field() and v.visible and not remote:
				if view.get_unit_display_position(uid).distance_to(u.position) > 0.01:
					flip_dir_ok = false
		if frame >= 400 and not forced_faint:
			# 确定性地制造一次倒地；单位入场中不可被攻击则顺延
			var victim = sim.get_active_unit("player")
			var killer = sim.get_active_unit("opponent")
			if victim != null and killer != null and victim.is_targetable():
				sim._apply_damage(killer, victim, "tackle", 10.0)
				forced_faint = true
		if frame == 620:
			# 中途重开：setup 必须能重置所有状态（视角保留）
			sim = MockSim.new()
			view.setup(sim, lib)
			_check(view.is_flipped() == (viewer == "opponent"), "%s: setup keeps viewer side" % tag)
			_check(view.get_barrel_ids().is_empty(), "%s: setup clears barrels" % tag)
	for t: String in ["damage", "projectile_launched", "projectile_ended", "terrain_changed", "unit_swapped", "attack_started",
			"card_played", "shield_applied", "shield_expired", "signature_telegraph", "signature_resolved", "signature_cancelled",
			"partner_summoned", "partner_skill_used", "partner_returned", "evolved", "status_applied", "skill_used",
			"barrel_warning", "barrel_landed", "barrel_damaged", "barrel_broken", "heal"]:
		_check(seen.has(t), "%s: mock emitted %s" % [tag, t])
	for k: String in saw:
		_check(bool(saw[k]), "%s: saw %s" % [tag, k])
	_check(flip_dir_ok, "%s: unit facing / position matches viewer orientation" % tag)
	if not use_atlas:
		_check(not view.get_terrain_renderer().is_using_atlas(), "%s: fallback terrain used" % tag)
	_check(view.get_terrain_renderer().get_terrain_texture("grass") != null, "%s: grass texture baked" % tag)
	for uid in sim.units:
		var u = sim.units[uid]
		if u.is_on_field():
			var v = view.get_unit_view(uid)
			_check(v != null, "%s: view for %s" % [tag, uid])
			if v != null:
				_check(v.dir >= 0 and v.dir < 8, "%s: dir range" % tag)
				_check(v.current_texture() != null, "%s: %s has frame texture" % [tag, uid])
	_check(view.take_min_text_px() >= ArenaView.MIN_TEXT_PX, "%s: overlay text >= %d px" % [tag, ArenaView.MIN_TEXT_PX])
	view.queue_free()
	await process_frame


# v3 事件逐项：进化、伙伴入场 / 技能 / 退场、木桶生命周期与奖励、状态、场地技能、木桶作为攻击目标
func _test_v3_events() -> void:
	var sim = UiMock.new()
	sim.drain_events()   # 开局的 unit_spawned 等不参与本测试（入场缩放会干扰体型断言）
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	# 进化：阶段、闪光 / 光环、光柱特效、飘字
	sim.evolve_unit("player_0")
	var texts_before: int = view.floating_text_count()
	_drain(sim, view)
	var v0 = view.get_unit_view("player_0")
	_check(v0.evo_aura > 0.0 and v0.evo_flash > 0.0, "evolved: flash + aura started")
	_check(view.get_pixel_effect_layer().has_kind(EffectLayer.Kind.PILLARS), "evolved: light pillars")
	_check(view.floating_text_count() >= texts_before + 2, "evolved: name + auto-unlocked texts")
	_tick_view(view, DT)
	_check(v0.evolution_stage == 2 and v0.max_stage == 2, "evolved: stage %d/%d" % [v0.evolution_stage, v0.max_stage])
	_check(v0.sprites.sprite_dir == "res://assets/pokemon/raichu", "evolved: stage 2 uses Raichu sprite")
	_check(v0.current_scale() > 1.0, "evolved: slightly larger body (no evolved sprite needed)")
	var joined := " ".join(view.get_floating_texts())
	_check(joined.contains(Loc.t("battle.fx.auto_unlocked")), "evolved: auto unlocked text shown (%s)" % joined)
	for i in 90:
		_tick_view(view, DT)
	_check(v0.evo_aura <= 0.0, "evolved: aura is short-lived")
	_check(v0.evolution_stage == 2, "evolved: stage marker persists")
	# 伙伴：入场特效 + 徽章；技能演出；退场
	sim.summon_partner("player", "player_2")
	_drain(sim, view)
	var pv = view.get_unit_view("player_2")
	_check(pv != null and pv.visible, "partner: view created and visible")
	_tick_view(view, DT)
	_check(pv.is_partner and pv.partner_left > 0.0, "partner: badge timer %.2f" % pv.partner_left)
	sim.settle()
	sim.use_partner_skill("player_2")   # bulbasaur：heal_pulse → 治疗主战
	var eff_before: int = view.get_effect_layer().effect_count()
	_drain(sim, view)
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.PLUS), "partner heal: green plus particles")
	_check(view.get_effect_layer().effect_count() > eff_before, "partner skill: effects spawned")
	# 伙伴技能 guard / volley / dash 都有演出
	var s2 = UiMock.new()
	s2.summon_partner("opponent", "opponent_1")   # squirtle：shell_guard
	s2.settle()
	var view2 := _make_view(s2)
	view2.set_field_rect(Rect2(0, 206, 720, 758))
	_drain(s2, view2)
	_tick_view(view2, DT)
	s2.use_partner_skill("opponent_1")
	_drain(s2, view2)
	_check(view2.get_effect_layer().has_kind(EffectLayer.Kind.DOME), "partner guard: dome on active")
	_check(not s2.get_active_unit("opponent").statuses.is_empty() or not s2.units["opponent_1"].statuses.is_empty(), "partner guard: taunt applied")
	_tick_view(view2, DT)
	_check(view2.get_unit_view("opponent_1").statuses.has("taunt"), "partner guard: taunt icon data on view")
	view2.free()
	# volley（皮卡丘作伙伴）与 dash（小火龙作伙伴）：自定义队伍
	var cfg: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("res://data/battle_config.json")) as Dictionary)
	cfg["teams"] = {"player": ["squirtle", "pikachu", "charmander"], "opponent": ["bulbasaur", "squirtle", "charmander"]}
	var s3 = UiMock.new(1, 0.0, cfg)
	var view3 := _make_view(s3)
	view3.set_field_rect(Rect2(0, 206, 720, 758))
	s3.summon_partner("player", "player_1")
	s3.settle()
	_drain(s3, view3)
	_tick_view(view3, DT)
	s3.use_partner_skill("player_1")
	_drain(s3, view3)
	_check(view3.get_effect_layer().has_kind(EffectLayer.Kind.FAN), "partner volley: fan rays")
	_check(s3.projectiles.size() >= 3, "partner volley: multiple projectiles (%d)" % s3.projectiles.size())
	s3._return_partner("player", "timeout")
	_drain(s3, view3)
	s3.units["player_2"].partner_cooldown = 0.0
	s3.summon_partner("player", "player_2")
	s3.settle()
	_drain(s3, view3)
	_tick_view(view3, DT)
	s3.use_partner_skill("player_2")
	_drain(s3, view3)
	_check(view3.get_effect_layer().has_kind(EffectLayer.Kind.STREAK), "partner dash: streak")
	view3.free()
	# 退场（timeout）：残影 + 隐藏
	sim._return_partner("player", "timeout")
	var ghosts_before: int = (view.get("_ghosts") as Array).size()
	_drain(sim, view)
	_tick_view(view, DT)
	_check(not pv.visible, "partner returned: view hidden")
	_check((view.get("_ghosts") as Array).size() > ghosts_before, "partner returned: ghost")
	# 木桶：预警 → 落地动画 → 受击闪烁 → 破坏碎片 + 奖励飘字（带图标）
	var b: Dictionary = sim.spawn_barrel(Vector2(240, 300))
	var bid: String = str(b["id"])
	_drain(sim, view)
	_tick_view(view, DT)
	_check(str(view.get_barrel_state(bid).get("state", "")) == "warning", "barrel: warning shown")
	var tl0: float = float(view.get_barrel_state(bid)["time_left"])
	_pump(sim, view, 10)
	_check(float(view.get_barrel_state(bid)["time_left"]) < tl0, "barrel: warning counts down")
	_pump(sim, view, 30)
	_check(str(view.get_barrel_state(bid).get("state", "")) == "landed", "barrel: landed")
	sim.damage_barrel(bid, 12, "player", "player_0")
	_drain(sim, view)
	_check(int(view.get_barrel_state(bid)["hp"]) == 28, "barrel: hp after hit (%s)" % str(view.get_barrel_state(bid)))
	_check(float((view.get("_barrels") as Dictionary)[bid]["flash"]) > 0.0, "barrel: hit flash")
	# 单位以木桶为攻击目标：前摇指向木桶不报错
	sim.auto_battle = true
	var u0 = sim.get_active_unit("player")
	sim._start_attack_at(u0, bid, Vector2(240, 300), "thunder_shock")
	_drain(sim, view)
	_tick_view(view, DT)
	await process_frame
	sim.auto_battle = false
	sim.damage_barrel(bid, 999, "player", "player_0")
	var tb: int = view.floating_text_count()
	_drain(sim, view)
	_check(view.get_barrel_ids().is_empty(), "barrel: removed when broken")
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.DEBRIS), "barrel: debris")
	var has_icon := false
	for tx in (view.get("_texts") as Array):
		if str((tx as Dictionary).get("icon", "")) != "":
			has_icon = true
	_check(view.floating_text_count() > tb and has_icon, "barrel: reward text with icon")
	# 状态：图标数据 + 飘字
	sim.apply_status("opponent_0", "burn", 3.0, "player_0")
	sim.apply_status("opponent_0", "mark", 3.0, "player_0")
	_drain(sim, view)
	_tick_view(view, DT)
	var ov = view.get_unit_view("opponent_0")
	_check(ov.statuses.has("burn") and ov.statuses.has("mark"), "status: icons data on view")
	await process_frame
	# 场地技能：地形切换 + 从施放者扩散
	sim.use_skill("player_0", "grassy_terrain")
	_drain(sim, view)
	_tick_view(view, DT)
	_check(view.get_terrain_renderer().get_terrain() == "grass", "field skill: terrain changed")
	_check(view.get_terrain_renderer().is_transitioning(), "field skill: animated wipe")
	await process_frame
	view.free()


# 自动绝招：满级 + 专属牌在手 → 头顶倒计时；窗口结束 → 同一张牌自动打出（card_played auto）→ 同一套预警演出
func _test_auto_signature() -> void:
	for viewer: String in ["player", "opponent"]:
		var sim = UiMock.new()
		var view := _make_view(sim)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		view.set_viewer_side(viewer)
		_tick_view(view, DT)
		var tag := "auto viewer=%s" % viewer
		_check(view.get_auto_countdown("player_0") < 0.0, tag + ": no countdown before max stage")
		sim.grant_signature("player_0")
		_drain(sim, view)
		_tick_view(view, DT)
		_check(view.get_auto_countdown("player_0") < 0.0, tag + ": no countdown at stage 1 with card")
		sim.evolve_unit("player_0")
		sim.set_pokeballs("player", 0)    # 自动释放不扣球
		_drain(sim, view)
		_pump(sim, view, 1)
		var window: float = float(sim.config.card("signature").get("manual_priority_window", 4.0))
		var c0: float = view.get_auto_countdown("player_0")
		_check(c0 > window - 0.2 and c0 <= window, tag + ": countdown starts near window (%.2f)" % c0)
		_pump(sim, view, 30)
		var c1: float = view.get_auto_countdown("player_0")
		_check(c1 < c0 - 0.9 and c1 > 0.0, tag + ": countdown decreases (%.2f -> %.2f)" % [c0, c1])
		var auto_seen := false
		var tele_seen := false
		for i in 120:
			sim.advance(DT)
			for ev in sim.drain_events():
				if str(ev["type"]) == "card_played" and bool(ev.get("auto", false)):
					auto_seen = true
				if str(ev["type"]) == "signature_telegraph":
					tele_seen = true
				view.handle_event(ev)
			_tick_view(view, DT)
			if auto_seen and tele_seen:
				break
		_check(auto_seen, tag + ": auto card_played after window")
		_check(tele_seen and not view.get_telegraph_ids().is_empty(), tag + ": same telegraph flow")
		_check(view.get_auto_countdown("player_0") < 0.0, tag + ": countdown hidden while channeling")
		await process_frame
		view.free()


# 拖拽瞄准预览的绝招区域必须与 sim 打出后生成的预警区域一致（两种形状、两种视角、射程内外）；伙伴 / 进化预览可绘制
func _test_aim_preview_shapes() -> void:
	for viewer: String in ["player", "opponent"]:
		var cases: Array = [
			["player", Vector2(30, -120), "circle in range"],
			["player", Vector2(-200, -400), "circle clamped to range"],
			["opponent", Vector2(60, 150), "line toward point"],
			["opponent", Vector2(0, 600), "line far point"],
		]
		for c: Array in cases:
			var side: String = c[0]
			var sim = UiMock.new()
			var view := _make_view(sim)
			view.set_viewer_side(viewer)
			view.set_field_rect(Rect2(0, 206, 720, 758))
			_tick_view(view, DT)
			var caster = sim.get_active_unit(side)
			var card: Dictionary = sim.grant_signature(caster.id)
			var point: Vector2 = caster.position + (c[1] as Vector2)
			view.set_aim_preview({"kind": "signature", "point": point, "unit_id": caster.id, "valid": true})
			await process_frame
			var shape: Dictionary = view.get_aim_shape()
			var tag := "aim %s viewer=%s" % [c[2], viewer]
			_check(not shape.is_empty(), tag + ": shape computed")
			sim.set_pokeballs(side, 5)
			var ok: bool = sim.play_card(side, str(card["card_id"]), {"point": point})
			_check(ok, tag + ": mock accepted signature")
			if shape.is_empty() or not ok or sim.telegraphs.is_empty():
				view.free()
				continue
			var tg: Dictionary = sim.telegraphs[0]
			_check(str(shape["shape"]) == str(tg["shape"]), tag + ": shape kind %s vs %s" % [shape["shape"], tg["shape"]])
			if str(tg["shape"]) == "circle":
				_check((shape["center"] as Vector2).distance_to(tg["center"]) < 0.01, tag + ": circle center %s vs %s" % [shape["center"], tg["center"]])
				_check(is_equal_approx(float(shape["radius"]), float(tg["radius"])), tag + ": radius")
				_check((shape["center"] as Vector2).distance_to(caster.position) <= float(shape["range"]) + 0.01, tag + ": center within range")
			else:
				_check((shape["origin"] as Vector2).distance_to(tg["origin"]) < 0.01, tag + ": line origin")
				_check((shape["direction"] as Vector2).distance_to(tg["direction"]) < 0.001, tag + ": line direction")
				_check(is_equal_approx(float(shape["length"]), float(tg["length"])), tag + ": line length = range")
				_check(is_equal_approx(float(shape["width"]), float(tg["width"])), tag + ": line width")
			# 其它预览类型与清除：只要求绘制无报错
			for pv: Dictionary in [
				{"kind": "signature", "point": point, "unit_id": caster.id, "valid": false, "reason_text": "LOW BALLS"},
				{"kind": "swap", "unit_id": str(sim.get_swap_target(viewer)), "valid": true},
				{"kind": "shield", "unit_id": str(sim.active[viewer]), "valid": false},
				{"kind": "partner", "unit_id": "%s_1" % viewer, "valid": true},
				{"kind": "partner", "unit_id": "%s_2" % viewer, "valid": false, "reason_text": "CD 8s"},
				{"kind": "evolve", "unit_id": str(sim.active[viewer]), "valid": true},
				{"kind": "evolve", "unit_id": str(sim.active[viewer]), "valid": false, "reason_text": "MAX"},
				{}]:
				view.set_aim_preview(pv)
				_tick_view(view, DT)
				await process_frame
			_check(view.get_aim_preview().is_empty() and view.get_aim_shape().is_empty(), tag + ": preview cleared")
			view.free()
	# 伙伴入场点：本方主战出生点 + 偏移，opponent 方偏移取反（与 mock 的入场位置一致）
	var sim2 = UiMock.new()
	var view2 := _make_view(sim2)
	for side: String in ["player", "opponent"]:
		sim2.summon_partner(side, "%s_1" % side)
		_check(view2.partner_spawn_world(side).distance_to(sim2.get_partner_unit(side).position) < 0.01, "partner spawn preview point %s" % side)
	view2.free()


func _test_remote_interpolation() -> void:
	var sim = UiMock.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	view.set_viewer_side("opponent")
	view.set_remote_mode(true)
	_tick_view(view, DT)
	var u = sim.get_active_unit("player")
	var start: Vector2 = u.position
	u.position = start + Vector2(60, -20)
	_tick_view(view, 1.0 / 60.0)
	var d1: Vector2 = view.get_unit_display_position(u.id)
	_check(d1.distance_to(start) > 1.0 and d1.distance_to(u.position) > 10.0, "remote: first frame moves part way (%s)" % d1)
	var prev_err: float = d1.distance_to(u.position)
	var monotonic := true
	for i in 30:
		_tick_view(view, 1.0 / 60.0)
		var e: float = view.get_unit_display_position(u.id).distance_to(u.position)
		if e > prev_err + 0.0001:
			monotonic = false
		prev_err = e
	_check(monotonic, "remote: error decreases monotonically")
	_check(prev_err < 0.5, "remote: converged within 0.5s (err %.3f)" % prev_err)
	u.position = start + Vector2(0, -300)
	_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(u.id).distance_to(u.position) < 0.01, "remote: large jump snaps")
	# 伙伴同样插值
	sim.summon_partner("player", "player_1")
	sim.settle()
	_drain(sim, view)
	_tick_view(view, 1.0 / 60.0)
	var pu = sim.get_partner_unit("player")
	var pstart: Vector2 = pu.position
	pu.position = pstart + Vector2(-50, -30)
	_tick_view(view, 1.0 / 60.0)
	var pd: Vector2 = view.get_unit_display_position(pu.id)
	_check(pd.distance_to(pstart) > 1.0 and pd.distance_to(pu.position) > 5.0, "remote: partner interpolates (%s)" % pd)
	for i in 40:
		_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(pu.id).distance_to(pu.position) < 0.5, "remote: partner converges")
	view.set_remote_mode(false)
	u.position = start
	_tick_view(view, 1.0 / 60.0)
	_check(view.get_unit_display_position(u.id).is_equal_approx(start), "local: display = sim position")
	# 投射物外推
	view.set_remote_mode(true)
	sim.projectiles.append({"id": "px", "move_id": "ember", "owner_id": "opponent_0", "side": "opponent",
		"position": Vector2(100, 200), "velocity": Vector2(300, 0), "travel_left": 1000.0})
	_tick_view(view, 0.0)
	_tick_view(view, 0.05)
	_tick_view(view, 0.05)
	var pp: Vector2 = view.get_projectile_display_position("px")
	_check(pp.distance_to(Vector2(130, 200)) < 0.01, "remote: projectile extrapolated by velocity (%s)" % pp)
	(sim.projectiles[0] as Dictionary)["position"] = Vector2(133, 200)
	_tick_view(view, 0.05)
	pp = view.get_projectile_display_position("px")
	_check(pp.distance_to(Vector2(133, 200)) < 0.01, "remote: new snapshot resets extrapolation (%s)" % pp)
	for i in 30:
		_tick_view(view, 0.05)
	pp = view.get_projectile_display_position("px")
	_check(pp.x <= 133.0 + 300.0 * ArenaView.EXTRAPOLATE_MAX + 0.01, "remote: extrapolation capped (%s)" % pp)
	sim.projectiles.clear()
	# 远程木桶：快照之间预警倒计时本地连续递减；新快照到达时以快照为准；快照移除后不再绘制
	var b: Dictionary = sim.spawn_barrel(Vector2(200, 250))
	var bid: String = str(b["id"])
	sim.drain_events()   # 模拟远程：事件丢失 / 晚到，只靠快照
	_tick_view(view, 0.0)
	var t0: float = float(view.get_barrel_state(bid)["time_left"])
	_tick_view(view, 0.1)
	_tick_view(view, 0.1)
	_check(absf(float(view.get_barrel_state(bid)["time_left"]) - (t0 - 0.2)) < 0.01, "remote: barrel warning counts down between snapshots")
	b["time_left"] = 0.5
	_tick_view(view, 0.0)
	_check(absf(float(view.get_barrel_state(bid)["time_left"]) - 0.5) < 0.01, "remote: snapshot resets barrel countdown")
	b["state"] = "landed"
	_tick_view(view, 0.05)
	_check(str(view.get_barrel_state(bid)["state"]) == "landed", "remote: barrel lands from snapshot alone")
	sim.barrels.clear()
	_tick_view(view, 0.05)
	_check(view.get_barrel_ids().is_empty(), "remote: barrel dropped once snapshot removes it")
	# 晚到的 barrel_broken 仍能播放碎片
	view.handle_event({"type": "barrel_broken", "barrel_id": bid, "position": Vector2(200, 250), "side": "opponent", "reward_kind": "draw", "amount": 0.5})
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.DEBRIS), "remote: late barrel_broken still plays debris")
	# 远程：快照先移除预警，signature_resolved 事件后到 → 仍按区域形状播放结算
	var caster = sim.get_active_unit("player")
	var card: Dictionary = sim.grant_signature(caster.id)
	sim.set_pokeballs("player", 5)
	sim.play_card("player", str(card["card_id"]), {"point": caster.position + Vector2(0, -100)})
	for ev in sim.drain_events():
		view.handle_event(ev)
	_tick_view(view, 0.05)
	var tg_id: String = str((sim.telegraphs[0] as Dictionary)["id"])
	_check(view.get_telegraph_ids().has(tg_id), "remote: telegraph shown")
	var saved: Array = sim.telegraphs.duplicate(true)
	sim.telegraphs.clear()
	_tick_view(view, 0.05)
	_check(not view.get_telegraph_ids().has(tg_id), "remote: telegraph hidden once snapshot drops it")
	var before: int = view.get_pixel_effect_layer().effect_count()
	view.handle_event({"type": "signature_resolved", "telegraph_id": tg_id, "unit_id": caster.id, "side": "player", "move_id": str((saved[0] as Dictionary)["move_id"]), "hit_ids": []})
	_check(view.get_pixel_effect_layer().effect_count() == before + 2 and view.get_pixel_effect_layer().has_kind(EffectLayer.Kind.ELEMENTAL), "remote: late resolve plays area and elemental effects")
	_check(view.get_shake_strength() > 0.0 and view.get_flash_alpha() > 0.0, "remote: late resolve shakes and flashes")
	await process_frame
	view.free()


# 切换语言：在飞的飘字按新语言渲染；单位、木桶等画面状态不变
func _test_locale_switch() -> void:
	Loc.set_locale("en")
	var sim = UiMock.new()
	var view := _make_view(sim)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	_tick_view(view, DT)
	sim.evolve_unit("player_0")
	sim.spawn_barrel(Vector2(120, 280))
	view.handle_event({"type": "signature_resolved", "telegraph_id": "tz", "unit_id": "player_0", "side": "player", "move_id": "thunderbolt", "hit_ids": []})
	_drain(sim, view)
	_tick_view(view, DT)
	var en_texts: Array[String] = view.get_floating_texts()
	var pos_before: Vector2 = view.get_unit_display_position("player_0")
	var barrels_before: Array = view.get_barrel_ids()
	_check(en_texts.has(Loc.t("battle.fx.miss")), "locale: en miss text (%s)" % str(en_texts))
	await process_frame
	Loc.set_locale("zh_CN")
	var zh_texts: Array[String] = view.get_floating_texts()
	_check(zh_texts.size() == en_texts.size(), "locale: same number of texts")
	_check(zh_texts.has(Loc.t("battle.fx.miss")) and Loc.t("battle.fx.miss") != "MISS", "locale: texts re-rendered in zh_CN (%s)" % str(zh_texts))
	_check(zh_texts != en_texts, "locale: text content changed")
	_check(view.get_unit_display_position("player_0").is_equal_approx(pos_before), "locale: unit state unchanged")
	_check(view.get_barrel_ids() == barrels_before, "locale: barrel state unchanged")
	_check(view.get_unit_view("player_0").evolution_stage == 2, "locale: evolution state unchanged")
	await process_frame
	await process_frame
	Loc.set_locale("en")
	view.free()


# ---------------------------------------------------------------- 2v2

func _make_2v2(viewer: String, ui_mock: bool = true):
	var sim = UiMock.new(3, 0.0, {}, MockSim.default_match_2v2()) if ui_mock else MockSim.new(3, 0.0, {}, MockSim.default_match_2v2())
	sim.drain_events()
	return sim


func _test_2v2_flip_and_colors() -> void:
	for viewer: String in ["a1", "a2", "b1", "b2"]:
		var sim = _make_2v2(viewer)
		var view := _make_view(sim)
		view.set_viewer_side(viewer)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		_pump(sim, view, 2)
		var tag := "2v2 %s" % viewer
		_check(view.is_flipped() == viewer.begins_with("b"), tag + ": B team viewer flipped (%s)" % view.is_flipped())
		var ar: Rect2 = view.get_arena_screen_rect()
		var mate: String = str(sim.teammates(viewer)[0])
		for side: String in sim.sides:
			var y: float = view.get_unit_screen_position(str(sim.active[side])).y
			var own_team: bool = sim.team_of(side) == sim.team_of(viewer)
			_check((y > ar.get_center().y) == own_team, tag + ": %s shown in %s half (y=%.0f)" % [side, "lower" if own_team else "upper", y])
			var rel := "self" if side == viewer else ("mate" if side == mate else "enemy")
			var want: Color = TeamView.SELF if rel == "self" else (TeamView.MATE if rel == "mate" else TeamView.ENEMY)
			_check(view.call("_side_color", side) == want, tag + ": %s ring / HP colour = %s" % [side, rel])
			var tcols: Array = view.call("_telegraph_colors", side)
			var want_t: Color = ArenaView.ALLY_TELEGRAPH if rel == "self" else (TeamView.MATE if rel == "mate" else ArenaView.ENEMY_TELEGRAPH)
			_check(tcols[0] == want_t, tag + ": %s telegraph colour = %s" % [side, rel])
			_check(view.call("_partner_color", side) == (TeamView.PARTNER_ENEMY if rel == "enemy" else TeamView.PARTNER_TEAM), tag + ": %s partner colour" % side)
		# 伙伴入场点：本席位出生点 + 偏移（B 队取反），与 mock 一致
		for side: String in sim.sides:
			sim.summon_partner(side, str(sim.teams[side][1])) if sim.partner_of_team(sim.team_of(side)) == "" else null
		_pump(sim, view, 1)
		for side: String in sim.sides:
			var pid: String = str(sim.partner[side])
			if pid != "":
				_check(view.partner_spawn_world(side).distance_to(sim.units[pid].position) < 0.5, tag + ": %s partner spawn point (%s vs %s)" % [side, view.partner_spawn_world(side), sim.units[pid].position])
		_check(sim.partner_of_team("A") != "" and sim.partner_of_team("B") != "", tag + ": one partner per team")
		var own_pid: String = sim.partner_of_team(sim.team_of(viewer))
		_check(view.get_unit_screen_position(own_pid).y > ar.get_center().y, tag + ": own team partner in lower half")
		# 2v2 特效密度降级；1v1 少量单位不降级；可手动覆盖
		_check(is_equal_approx(view.get_effect_density(), ArenaView.CROWDED_DENSITY), tag + ": 2v2 effect density lowered (%.2f)" % view.get_effect_density())
		view.set_effect_density(0.4)
		_tick_view(view, DT)
		_check(is_equal_approx(view.get_effect_density(), 0.4), tag + ": density override")
		view.set_effect_density(0.0)
		_tick_view(view, DT)
		_check(is_equal_approx(view.get_effect_density(), ArenaView.CROWDED_DENSITY), tag + ": density back to auto")
		view.free()
	var sim1 = UiMock.new()
	var v1 := _make_view(sim1)
	_tick_view(v1, DT)
	_check(is_equal_approx(v1.get_effect_density(), 1.0), "1v1: full effect density")
	_check(v1.call("_side_color", "player") == ArenaView.ALLY_COLOR and v1.call("_side_color", "opponent") == ArenaView.ENEMY_COLOR, "1v1 colours unchanged")
	_check(not v1.is_flipped(), "1v1 player not flipped")
	v1.set_viewer_side("opponent")
	_check(v1.is_flipped(), "1v1 opponent flipped")
	v1.free()
	# 密度降低时同一调用生成的粒子更少
	var fx: Node2D = EffectLayer.new()
	fx.spawn_sparks(Vector2.ZERO, Color.WHITE, 10, 20.0)
	fx.density = 0.6
	fx.spawn_sparks(Vector2.ZERO, Color.WHITE, 10, 20.0)
	var effects: Array = fx.get("_effects")
	_check(effects.size() == 2 and int(effects[0]["n"]) == 10 and int(effects[1]["n"]) == 6, "sparks scaled by density (%s)" % str(effects.map(func(e: Dictionary) -> int: return int(e["n"]))))
	fx.free()


# 6 只单位挤在一起：2 个绝招预警（队友 + 敌人）、2 个自动绝招倒计时（本人 + 敌人）、木桶预警、脚下标签 → 互不重叠
func _test_2v2_label_avoidance() -> void:
	for loc: String in ["en", "zh_CN"]:
		Loc.set_locale(loc)
		var sim = _make_2v2("a1")
		# 放进 360×640 的 SubViewport：文字下限按真实物理像素计算
		var vp := SubViewport.new()
		vp.size = Vector2i(360, 640)
		root.add_child(vp)
		var view: Node2D = ArenaView.new()
		vp.add_child(view)
		view.setup(sim, SpriteLibrary.new())
		for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
			n.set_process(false)
		view.set_viewer_side("a1")
		view.set_field_rect(Rect2(0, 103, 360, 379))   # 360×640 手机的战场矩形
		sim.summon_partner("a1", "a1_1")
		sim.summon_partner("b2", "b2_1")
		sim.settle()
		var pts := [Vector2(220, 300), Vector2(260, 300), Vector2(240, 330), Vector2(200, 270), Vector2(280, 270), Vector2(240, 260)]
		var ids: Array = [sim.active["a1"], sim.active["a2"], sim.active["b1"], sim.active["b2"], sim.partner["a1"], sim.partner["b2"]]
		for i in ids.size():
			sim.units[str(ids[i])].position = pts[i]
		for side: String in ["a1", "b1"]:
			var u = sim.get_active_unit(side)
			while u.evolution_stage < u.max_evolution_stage:
				sim.evolve_unit(u.id)
			sim.grant_signature(u.id)
			u.signature_ready_time = 1.0
		sim._start_signature(sim.get_active_unit("a2"), str(sim.get_active_unit("a2").signature_move_id), Vector2(240, 120))
		sim._start_signature(sim.get_active_unit("b2"), str(sim.get_active_unit("b2").signature_move_id), Vector2(240, 450))
		sim.spawn_barrel(Vector2(240, 230))
		_drain(sim, view)
		for i in 3:
			_tick_view(view, DT)
			await process_frame
		view.take_min_text_px()
		_tick_view(view, DT)
		await process_frame
		var labels: Array = view.get_overlay_labels()
		var kinds: Dictionary = {}
		for lab in labels:
			kinds[str(lab["kind"])] = int(kinds.get(str(lab["kind"]), 0)) + 1
		_check(int(kinds.get("telegraph", 0)) == 2, "%s: both telegraph pills drawn (%s)" % [loc, kinds])
		_check(int(kinds.get("auto", 0)) == 2, "%s: both auto countdowns drawn (%s)" % [loc, kinds])
		var overlaps := 0
		for i in labels.size():
			for j in range(i + 1, labels.size()):
				if (labels[i]["rect"] as Rect2).intersects(labels[j]["rect"]):
					overlaps += 1
		_check(overlaps == 0, "%s: 6 units clustered - labels do not overlap (%d overlaps in %d labels)" % [loc, overlaps, labels.size()])
		var field: Rect2 = view.field_rect
		for lab in labels:
			var r: Rect2 = lab["rect"]
			_check(r.position.x >= field.position.x - 0.5 and r.end.x <= field.end.x + 0.5 and r.position.y >= field.position.y - 0.5 and r.end.y <= field.end.y + 0.5, "%s: label %s inside field (%s)" % [loc, lab["kind"], r])
		# 他人的自动倒计时只显示秒数；本人显示完整文案
		for lab in labels:
			if str(lab["kind"]) == "auto":
				var txt: String = str(lab["text"])
				_check(txt.length() <= 12, "%s: auto countdown label compact (%s)" % [loc, txt])
		var min_px: int = view.take_min_text_px()
		_check(min_px >= 10 and min_px < 40, "%s: crowded overlay text >= 10px (%d)" % [loc, min_px])
		# 散开后：4 名玩家主战脚下都有标签（我方 / 队友 / 对手 1、2），互不重叠
		sim.telegraphs.clear()
		for side: String in sim.sides:
			sim.get_active_unit(side).position = Vector2(sim.call("_spawn_of", side)[0], sim.call("_spawn_of", side)[1])
			sim.get_active_unit(side).state = "idle"
			sim.get_active_unit(side).signature_ready_time = 9.0
		for i in 2:
			_tick_view(view, DT)
			await process_frame
		var tags: Array = view.get_overlay_labels().filter(func(l: Dictionary) -> bool: return str(l["kind"]) == "tag")
		_check(tags.size() == 4, "%s: 4 player tags when spread out (%d)" % [loc, tags.size()])
		for tg in tags:
			var side: String = str(tg["side"])
			_check(str(tg["text"]) == BattleText.resolve(TeamView.tag_ref(sim, "a1", side)), "%s: tag text for %s (%s)" % [loc, side, tg["text"]])
		_check(BattleText.resolve(TeamView.tag_ref(sim, "a1", "b2")) == Loc.t("battle.tag.foe", {"n": 2}), "%s: b2 is FOE 2 for a1" % loc)
		vp.free()
	Loc.set_locale("en")


# 2v2 mock 自动对战 6 秒：两种视角都无报错，单位都被画出
func _test_2v2_battle() -> void:
	for viewer: String in ["a2", "b1"]:
		var sim = MockSim.new(5, 0.0, {}, MockSim.default_match_2v2())
		var view := _make_view(sim)
		view.set_viewer_side(viewer)
		view.set_field_rect(Rect2(0, 206, 720, 758))
		for i in 180:
			_pump(sim, view, 1)
			if i % 30 == 0:
				await process_frame
		_check(view.get_unit_view(str(sim.active[viewer])) != null, "2v2 %s: own active has a view" % viewer)
		var visible := 0
		for side: String in sim.sides:
			var v = view.get_unit_view(str(sim.active[side]))
			if v != null and v.visible:
				visible += 1
		_check(visible == 4, "2v2 %s: 4 active units visible (%d)" % [viewer, visible])
		view.free()

