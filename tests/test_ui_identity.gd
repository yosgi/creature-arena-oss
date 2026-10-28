extends SceneTree

# v7 战斗个性表现层测试（docs/v7_unite_contract.md 第 5、6 节）：godot --headless --path . -s res://tests/test_ui_identity.gd
# - 定位徽章：五定位外形 / 颜色两两不同、真正画出（SubViewport）、旧职业 id 与未知 id 仍能画；HUD 状态卡 / 换人牌与队伍选择显示徽章。
# - 内容索引与图鉴：每个形态的定位 = 进化线定位且属于五定位，姿态属于 roles.json；定位筛选固定五项、按顺序；进化变化给出姿态变化。
# - 图鉴详情：定位 + 来源 + 姿态；设计卡只显示词表里存在的条目（临时注入 Loc 词条），缺失时整卡隐藏，从不显示原始 key。
# - 派生招式 id "<move>@<form>"：Loc.move_name / BattleText / VfxLibrary / DexModel 都按基础招式。
# - identity_proc：每种效果类型的回退特效（全 / 低特效）都能生成且不报错；进化线 vfx_profiles 与全局 profile 的解析顺序。
# - 区域：按快照 zones 绘制（危险区标记、绘制顺序、低特效省略装饰、消失后淡出），只有事件时本地倒计时；计数标记最多 5 个。
# - knockback / blink 表现；音效：identity_proc.sfx 先查进化线 sfx_sounds 再查全局，缺失静音，节流与 own_only。
# 全程零 error / warning（含缺 Loc key 告警）。

const RoleBadge := preload("res://scripts/view/role_badge.gd")
const RoleBadgeControl := preload("res://scripts/ui_kit/role_badge_control.gd")
const UnitView := preload("res://scripts/view/unit_view.gd")
const ArenaView := preload("res://scripts/view/arena_view.gd")
const EffectLayer := preload("res://scripts/view/effect_layer.gd")
const SpriteLibrary := preload("res://scripts/view/sprite_library.gd")
const VfxLibrary := preload("res://scripts/view/vfx_library.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const BattleText := preload("res://scripts/ui/battle_text.gd")
const UiMock := preload("res://tests/ui_mock_sim.gd")
const ContentIndex := preload("res://scripts/progress/content_index.gd")
const DexModel := preload("res://scripts/ui_kit/dex_model.gd")
const PokedexScreen := preload("res://scripts/app/pokedex_screen.gd")
const TeamPicker := preload("res://scripts/app/team_picker_screen.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")
const SfxPlayer := preload("res://scripts/audio/sfx_player.gd")
const Loc := preload("res://scripts/i18n/loc.gd")

const DT := 1.0 / 30.0
const EFFECT_TYPES: Array[String] = ["chain", "knockback", "zone", "shield", "counter_add", "counter_set", "counter_consume",
	"self_dash", "blink", "bonus_damage", "apply_status", "grab", "heal", "buff", "cooldown", "temp_stance", "redirect", "reflect", "mystery"]
# 契约 5.3 指定的回退基元
const EXPECTED_PRIM := {
	"chain": "bolt", "knockback": "streak", "zone": "ring", "shield": "dome", "counter_add": "pip", "self_dash": "speedlines",
	"blink": "speedlines", "bonus_damage": "elemental", "apply_status": "ring", "grab": "converge", "heal": "plus",
}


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


class FakeProgress extends RefCounted:
	var content = null
	var unlocked: Dictionary = {}
	var seen: Dictionary = {}

	func dex_state(fid: String) -> String:
		if not content.has_form(fid):
			return "unseen"
		if unlocked.has(content.family_of(fid)):
			return "unlocked"
		return "seen" if seen.has(fid) else "unseen"

	func dex_counts() -> Dictionary:
		var counts := {"unseen": 0, "seen": 0, "unlocked": 0}
		for f in content.forms:
			var st := dex_state(str((f as Dictionary)["id"]))
			counts[st] = int(counts[st]) + 1
		return counts

	func is_family_unlocked(fam: String) -> bool:
		return unlocked.has(fam)


var logger := CaptureLogger.new()
var failures: Array[String] = []
var checks := 0
var vp: SubViewport
var _injected: Array = []


func _check(cond: bool, label: String) -> void:
	checks += 1
	if not cond:
		failures.append(label)
		printerr("FAIL: ", label)


func _initialize() -> void:
	OS.add_logger(logger)
	Loc.warn_missing = true
	Loc.set_locale("en")
	_run.call_deferred()


func _run() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(720, 1280)
	root.add_child(vp)
	await _test_badges()
	_test_content_and_filter()
	await _test_pokedex_detail()
	_test_move_suffix()
	await _test_identity_proc()
	await _test_zones()
	await _test_counters_knockback_blink()
	await _test_hud_badges()
	await _test_team_picker()
	await _test_sfx()
	_clear_injected()
	vp.queue_free()
	await process_frame
	Loc.set_locale("en")
	OS.remove_logger(logger)
	_check(logger.lines.is_empty(), "no engine errors/warnings (incl. missing Loc keys): %s" % [logger.lines])
	if failures.is_empty():
		print("test_ui_identity: OK (%d checks)" % checks)
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: " + f)
		print("test_ui_identity: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)


func _frames(n: int = 2) -> void:
	for i in n:
		await process_frame


# 临时词条（中英文都写，测试结束清掉）
func _inject(key: String, en: String, zh: String) -> void:
	(Loc.table("en") as Dictionary)[key] = en
	(Loc.table("zh_CN") as Dictionary)[key] = zh
	_injected.append(key)


func _clear_injected() -> void:
	for key in _injected:
		(Loc.table("en") as Dictionary).erase(key)
		(Loc.table("zh_CN") as Dictionary).erase(key)
	_injected.clear()


func _texts(node: Node) -> String:
	var out: Array[String] = []
	_collect_texts(node, out)
	return "\n".join(out)


func _collect_texts(node: Node, out: Array[String]) -> void:
	if node is Label and (node as Label).is_visible_in_tree():
		out.append((node as Label).text)
	elif node is Button and (node as Button).is_visible_in_tree():
		out.append((node as Button).text)
	for c in node.get_children():
		_collect_texts(c, out)


# ---------------------------------------------------------------- 徽章

func _test_badges() -> void:
	_check(RoleBadge.ROLES == IdentityData.ROLES, "badge roles == IdentityData.ROLES")
	var shapes := {}
	var colors: Array[Color] = []
	for r in RoleBadge.ROLES:
		_check(RoleBadge.is_unite(r), "%s is a UNITE role" % r)
		shapes[RoleBadge.shape(r)] = true
		colors.append(RoleBadge.color(r))
		var sil := RoleBadge.silhouette(r, Vector2.ZERO, 10.0)
		_check(sil.size() >= 3, "%s silhouette has a polygon (%d)" % [r, sil.size()])
		_check(not Geometry2D.triangulate_polygon(sil).is_empty(), "%s silhouette triangulates" % r)
	_check(shapes.size() == 5, "5 distinct badge shapes (%s)" % [shapes.keys()])
	var min_d := 9.0
	for i in colors.size():
		for j in range(i + 1, colors.size()):
			var a := colors[i]
			var b := colors[j]
			min_d = minf(min_d, Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length())
	_check(min_d > 0.25, "5 badge colors clearly distinct (min RGB distance %.2f)" % min_d)
	# 外形面积相近（不能有一种明显更小，手机上看不清）
	var areas: Array[float] = []
	for r in RoleBadge.ROLES:
		areas.append(_area(RoleBadge.silhouette(r, Vector2.ZERO, 10.0)))
	_check(areas.min() > areas.max() * 0.4, "badge areas comparable (%s)" % [areas])
	for r in RoleBadge.LEGACY_ROLES:
		_check(RoleBadge.is_legacy(r) and RoleBadge.shape(r) == "legacy_" + r, "old role %s keeps legacy badge" % r)
		_check(UnitView.ROLE_COLORS.has(r), "UnitView.ROLE_COLORS still lists %s" % r)
	_check(RoleBadge.shape("whatever") == "dot", "unknown role -> neutral dot")
	# 真正画出来：五定位 + 旧职业 + 未知
	var canvas := Control.new()
	canvas.size = Vector2(720, 120)
	vp.add_child(canvas)
	var drawn := [0]
	canvas.draw.connect(func() -> void:
		var x := 20.0
		var all_roles: Array = []
		all_roles.append_array(RoleBadge.ROLES)
		all_roles.append_array(RoleBadge.LEGACY_ROLES)
		all_roles.append_array(["", "unknown"])
		for r in all_roles:
			UnitView.draw_role_badge(canvas, Vector2(x, 40), str(r), 7.0, 1.0)
			RoleBadge.draw(canvas, Vector2(x, 90), str(r), 14.0, 0.6)
			x += 60.0
			drawn[0] += 1)
	canvas.queue_redraw()
	await _frames(3)
	_check(drawn[0] >= 11, "all badges drawn inside a real draw pass (%d)" % drawn[0])
	var ctl := RoleBadgeControl.new("defender", 12.0)
	vp.add_child(ctl)
	await _frames(2)
	_check(ctl.custom_minimum_size.x >= 24.0 and ctl.mouse_filter == Control.MOUSE_FILTER_IGNORE, "badge control sized and click-through")
	ctl.set_role("ranged")
	await _frames(1)
	_check(str(ctl.role) == "ranged", "badge control accepts old role id")
	canvas.queue_free()
	ctl.queue_free()


static func _area(p: PackedVector2Array) -> float:
	var s := 0.0
	for i in p.size():
		var a := p[i]
		var b := p[(i + 1) % p.size()]
		s += a.x * b.y - b.x * a.y
	return absf(s) * 0.5


# ---------------------------------------------------------------- 内容索引 / 筛选

func _test_content_and_filter() -> void:
	var content = ContentIndex.load_default()
	var stances: Dictionary = IdentityData.roles().get("stances", {})
	var bad_role: Array = []
	var bad_stance: Array = []
	var bad_source: Array = []
	for f in content.forms:
		var fid: String = str((f as Dictionary)["id"])
		var fam: String = content.family_of(fid)
		var role: String = content.form_role(fid)
		if not IdentityData.ROLES.has(role) or role != content.family_role(fam) or role != IdentityData.family_role(fam):
			bad_role.append("%s=%s" % [fid, role])
		if not stances.has(content.form_stance(fid)):
			bad_stance.append("%s=%s" % [fid, content.form_stance(fid)])
		if not IdentityData.ROLE_SOURCES.has(content.form_role_source(fid)):
			bad_source.append(fid)
		_check(Loc.has_key("stance." + content.form_stance(fid)), "stance name localized for %s" % fid)
	_check(bad_role.is_empty(), "every form shows its family UNITE role: %s" % [bad_role])
	_check(bad_stance.is_empty(), "every form has a roles.json stance: %s" % [bad_stance])
	_check(bad_source.is_empty(), "every form has a role source: %s" % [bad_source])
	_check(content.form_role("pikachu") == "attacker" and content.form_role("raichu") == "attacker", "Pikachu line is Attacker")
	_check(content.form_role_source("raichu") == "unite_extended" and content.form_source_note("raichu") != "", "Raichu is an official start / project extension with a note")
	for r in IdentityData.ROLES:
		_check(Loc.has_key("role." + r) and Loc.has_key("role.%s.desc" % r), "role.%s name + desc" % r)
	for src in IdentityData.ROLE_SOURCES:
		_check(Loc.has_key("role_source." + src), "role_source.%s" % src)
	for sid in stances:
		_check(Loc.has_key("stance." + str(sid)), "stance.%s" % sid)
	Loc.set_locale("zh_CN")
	var zh := []
	for r in IdentityData.ROLES:
		zh.append(Loc.role_name(r))
	_check(zh == ["攻击型", "敏捷型", "平衡型", "防御型", "辅助型"], "zh role names (%s)" % [zh])
	Loc.set_locale("en")
	# 筛选：固定五定位、固定顺序
	var p := FakeProgress.new()
	p.content = content
	p.unlocked["weedle"] = true
	var m = DexModel.new(p)
	_check(m.role_options() == IdentityData.ROLES, "dex role filter lists the 5 roles in order (%s)" % [m.role_options()])
	_check(DexModel.ROLE_ORDER == IdentityData.ROLES, "DexModel.ROLE_ORDER fixed")
	var f := DexModel.default_filter()
	f["role"] = "speedster"
	var ids: Array[String] = m.filter_ids(f)
	_check(ids.has("weedle") and ids.has("kakuna") and ids.has("beedrill"), "speedster filter keeps the whole Weedle line (%s)" % [ids])
	# 进化变化：定位不变，姿态变化
	var delta: Dictionary = m.evolution_delta("weedle")
	_check(not delta.is_empty() and delta.has("stance"), "evolution delta has stance")
	if delta.has("stance"):
		_check(delta["stance"] == [content.form_stance("weedle"), content.form_stance("kakuna")], "stance delta weedle -> kakuna (%s)" % [delta["stance"]])
		_check((delta["role"] as Array)[0] == (delta["role"] as Array)[1], "role stays the same within the line")


# ---------------------------------------------------------------- 图鉴详情

func _dex(p) -> Control:
	var dex: Control = PokedexScreen.new()
	dex.setup(p)
	vp.add_child(dex)
	return dex


func _test_pokedex_detail() -> void:
	var content = ContentIndex.load_default()
	var p := FakeProgress.new()
	p.content = content
	for fam in ["bulbasaur", "pikachu", "weedle"]:
		p.unlocked[fam] = true
	p.seen["vulpix"] = true
	# 内容批次已为妙蛙草写了完整设计卡：先摘掉它的真实词条，只留下面注入的三条（测试结束放回）
	var ivy_stash := {}
	for loc_code in ["en", "zh_CN"]:
		var tb0: Dictionary = Loc.table(loc_code)
		for k in tb0.keys():
			if String(k).begins_with("identity.ivysaur."):
				ivy_stash[[loc_code, k]] = tb0[k]
				tb0.erase(k)
	_inject("identity.ivysaur.playstyle", "Plants seeds, then cashes them in.", "先种下标记，再兑现。")
	_inject("identity.ivysaur.counter", "Leave the warning area.", "离开预警区。")
	_inject("identity.ivysaur.evolve", "Seeds last longer.", "标记持续更久。")
	_inject("identity.bulbasaur.evolve", "Should never show on stage 1.", "第一阶段不显示。")
	_inject("identity.bulbasaur.playstyle", "Seed marks.", "种子标记。")
	for locale in ["en", "zh_CN"]:
		Loc.set_locale(locale)
		var dex := _dex(p)
		await _frames(3)
		# 列表徽章：已遇见 / 已解锁显示，未遇见隐藏
		var cells: Dictionary = dex.cells
		_check(((cells["pikachu"] as Dictionary)["badge"] as Control).visible, "[%s] unlocked cell shows role badge" % locale)
		_check(((cells["vulpix"] as Dictionary)["badge"] as Control).visible, "[%s] seen cell shows role badge" % locale)
		_check(not ((cells["geodude"] as Dictionary)["badge"] as Control).visible, "[%s] unseen cell hides role badge" % locale)
		_check(str(((cells["kakuna"] as Dictionary)["badge"] as Control).get("role")) == "speedster", "[%s] Kakuna cell badge = family role" % locale)
		dex.open_detail("ivysaur", false)
		await _frames(3)
		var d: Control = dex.detail
		var card := d.find_child("DesignCard", true, false)
		_check(card != null, "[%s] design card shown when identity keys exist" % locale)
		_check(d.find_child("Design_playstyle", true, false) != null and d.find_child("Design_counter", true, false) != null, "[%s] present design entries shown" % locale)
		_check(d.find_child("Design_evolve", true, false) != null, "[%s] stage-2 form shows evolve entry" % locale)
		_check(d.find_child("Design_strength", true, false) == null and d.find_child("Design_weakness", true, false) == null, "[%s] missing design entries hidden" % locale)
		var all := _texts(d)
		_check(not all.contains("identity."), "[%s] no raw identity keys shown" % locale)
		_check(all.contains(Loc.t("identity.ivysaur.playstyle")), "[%s] design text rendered" % locale)
		_check(d.find_child("RoleTag", true, false) != null and all.contains(Loc.role_name("attacker")), "[%s] role tag with name" % locale)
		_check(all.contains(Loc.t("role.attacker.desc")), "[%s] role duty line" % locale)
		_check(all.contains(Loc.t("pokedex.detail.role_source", {"source": Loc.t("role_source.unite")})), "[%s] official source label" % locale)
		_check(all.contains(Loc.t("pokedex.detail.stance", {"stance": Loc.t("stance." + content.form_stance("ivysaur"))})), "[%s] stance label" % locale)
		_check(_no_overflow(d), "[%s] detail fits 720 wide" % locale)
		# 第一阶段：不显示进化质变
		dex.open_detail("bulbasaur", false)
		await _frames(2)
		_check(dex.detail.find_child("Design_playstyle", true, false) != null and dex.detail.find_child("Design_evolve", true, false) == null, "[%s] stage-1 hides evolve entry" % locale)
		# 没有任何设计文案：整卡隐藏
		# 先临时摘掉皮卡丘的设计文案（内容批次会逐步补齐各形态的词条），检查后放回
		var stash := {}
		for loc_code in ["en", "zh_CN"]:
			var tb: Dictionary = Loc.table(loc_code)
			for k in tb.keys():
				if String(k).begins_with("identity.pikachu."):
					stash[[loc_code, k]] = tb[k]
					tb.erase(k)
		dex.open_detail("pikachu", false)
		await _frames(2)
		_check(dex.detail.find_child("DesignCard", true, false) == null, "[%s] no design card without keys" % locale)
		for sk in stash:
			(Loc.table(String(sk[0])) as Dictionary)[sk[1]] = stash[sk]
		# 官方起点·项目延伸 + 来源说明
		dex.open_detail("raichu", false)
		await _frames(2)
		var rt := _texts(dex.detail)
		_check(rt.contains(Loc.t("role_source.unite_extended")) and rt.contains(Loc.t("role_source.note.raichu")), "[%s] Raichu source + note" % locale)
		# 姿态变化（独角虫 → 铁壳蛹）
		dex.open_detail("weedle", false)
		await _frames(2)
		_check(dex.detail.find_child("Evolve_stance", true, false) != null, "[%s] evolution shows the stance change" % locale)
		# 未遇见：不显示定位与设计卡
		dex.open_detail("geodude", false)
		await _frames(2)
		_check(dex.detail.find_child("RoleTag", true, false) == null and dex.detail.find_child("DesignCard", true, false) == null, "[%s] unseen detail hides role and design" % locale)
		dex.queue_free()
		await _frames(1)
	Loc.set_locale("en")
	_clear_injected()
	for sk in ivy_stash:
		(Loc.table(String(sk[0])) as Dictionary)[sk[1]] = ivy_stash[sk]


func _no_overflow(node: Node) -> bool:
	if node is Control and (node as Control).is_visible_in_tree():
		var r := (node as Control).get_global_rect()
		if r.end.x > 720.5:
			printerr("overflow: ", node.name, " ", r)
			return false
	for c in node.get_children():
		if not _no_overflow(c):
			return false
	return true


# ---------------------------------------------------------------- 派生招式 id

func _test_move_suffix() -> void:
	_check(Loc.base_move_id("canon_thunderbolt@raichu") == "canon_thunderbolt" and Loc.base_move_id("tackle") == "tackle", "Loc.base_move_id strips @form")
	_check(Loc.move_name("thunderbolt@raichu") == Loc.move_name("thunderbolt"), "Loc.move_name strips @form (%s)" % Loc.move_name("thunderbolt@raichu"))
	var cfg := {"moves": {"thunderbolt": {"display_name": "thunderbolt", "type": "electric", "kind": "projectile"},
		"zap@raichu": {"base_id": "thunderbolt", "power": 9}}}
	_check(BattleText.base_move_id("zap@raichu", cfg) == "thunderbolt", "base_id from config wins")
	_check(BattleText.base_move_id("thunderbolt@raichu", {}) == "thunderbolt", "BattleText strips @form without config")
	_check(BattleText.resolve(BattleText.move_ref("thunderbolt@raichu", cfg)) == BattleText.resolve(BattleText.move_ref("thunderbolt", cfg)), "move_ref uses the base move")
	_check(str(BattleText.move_def("thunderbolt@pikachu", cfg).get("type", "")) == "electric", "move_def falls back to the base move")
	var lib = VfxLibrary.new()
	_check(lib.resolve_id("thunderbolt@raichu", {}) == lib.resolve_id("thunderbolt", {}) and lib.resolve_id("thunderbolt", {}) == "thunderbolt", "vfx profile resolves through @form")
	_check(lib.resolve_id("x@raichu", {"base_id": "thunderbolt"}) == "thunderbolt", "vfx profile uses base_id")
	_check(lib.resolve_id("thunderbolt@raichu", {"vfx_profile": "flamethrower"}) == "flamethrower", "derived move's own vfx_profile wins")
	var content = ContentIndex.load_default()
	var p := FakeProgress.new()
	p.content = content
	var m = DexModel.new(p)
	_check(m.move_name("thunderbolt@raichu") == m.move_name("thunderbolt"), "DexModel.move_name strips @form")
	_check(not m.move_def("thunderbolt@raichu").is_empty(), "DexModel.move_def falls back to the base move")


# ---------------------------------------------------------------- identity_proc

func _make_view(sim) -> Node2D:
	var view: Node2D = ArenaView.new()
	vp.add_child(view)
	view.setup(sim, SpriteLibrary.new())
	for n: Node in [view, view.get_terrain_renderer(), view.get_effect_layer(), view.get_pixel_effect_layer()]:
		n.set_process(false)
	view.set_field_rect(Rect2(0, 206, 720, 758))
	return view


func _tick(view: Node2D, dt: float = DT) -> void:
	view._process(dt)
	view.get_terrain_renderer()._process(dt)
	view.get_effect_layer()._process(dt)
	view.get_pixel_effect_layer()._process(dt)


func _proc(view: Node2D, effects: Array, extra: Dictionary = {}) -> Dictionary:
	var ev := {"type": "identity_proc", "unit_id": "player_0", "side": "player", "family": "pikachu", "form": "pikachu",
		"identity_key": "electric_strafe_pressure", "rule_id": "test_rule", "effects": effects, "target_id": "opponent_0",
		"position": Vector2(240, 200), "vfx": "", "sfx": ""}
	ev.merge(extra, true)
	view.handle_event(ev)
	var log: Array = view.get_identity_log()
	return log[log.size() - 1] if not log.is_empty() else {}


func _test_identity_proc() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	_tick(view)
	await _frames(2)
	for low in [false, true]:
		view.set_effect_density(0.4 if low else 1.0)
		_check(view.is_low_effects() == low, "low effects = %s" % low)
		for what in EFFECT_TYPES:
			view.get_effect_layer().clear()
			var e := {"do": what, "status": "paralysis", "id": "charge", "n": 1, "radius": 80, "distance": 60, "to": "self" if what == "shield" else "target"}
			var to: Variant = [Vector2(300, 160), Vector2(340, 120)] if what == "chain" else (Vector2(200, 300) if what in ["self_dash", "blink"] else null)
			var entry := _proc(view, [e], {"to": to} if to != null else {})
			var prims: Array = entry.get("prims", [])
			_check(str(entry.get("profile", "x")) == "" and not prims.is_empty(), "[low=%s] %s fallback spawns primitives (%s)" % [low, what, prims])
			if EXPECTED_PRIM.has(what):
				_check(prims.has(EXPECTED_PRIM[what]), "[low=%s] %s fallback uses %s (%s)" % [low, what, EXPECTED_PRIM[what], prims])
			_tick(view)
			await process_frame
		# 只给效果名（字符串数组）也能处理
		var e2 := _proc(view, ["heal", "chain"])
		_check((e2.get("effects", []) as Array) == ["heal", "chain"], "[low=%s] string effects accepted" % low)
	view.set_effect_density(0.0)
	# 链：多跳依次连线
	view.get_effect_layer().clear()
	var chain := _proc(view, [{"do": "chain", "count": 2}], {"to": [Vector2(300, 160), Vector2(340, 120), Vector2(380, 160)]})
	_check((chain["prims"] as Array).count("bolt") == 3, "chain: one bolt per hop (%s)" % [chain["prims"]])
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.BOLT), "chain: bolt on the effect layer")
	# self_dash / blink：起点残影
	var ghosts_before: int = (view.get("_ghosts") as Array).size()
	var dash := _proc(view, [{"do": "self_dash", "dir": "away", "distance": 80}], {"to": Vector2(120, 420)})
	_check((dash["prims"] as Array).has("ghost") and (view.get("_ghosts") as Array).size() > ghosts_before, "self_dash leaves a ghost at the origin")
	# 全局 profile：vfx 指向全局同名 profile
	var glob := _proc(view, [{"do": "chain"}], {"vfx": "thunderbolt"})
	_check(str(glob["profile"]) == "thunderbolt" and str((glob["prims"] as Array)[0]).begins_with("profile:"), "global profile resolved (%s)" % [glob])
	# 进化线 vfx_profiles 优先于全局
	var lib = view.get_vfx_library()
	var fam_profile: Dictionary = (lib.profile("thunderbolt") as Dictionary).duplicate(true)
	lib.set_family_profiles("pikachu", {"identity_pikachu": fam_profile, "thunderbolt": lib.profile("flamethrower")})
	var famp := _proc(view, [{"do": "chain"}], {"vfx": "identity_pikachu"})
	_check(str(famp["profile"]) == "identity/pikachu/identity_pikachu", "family vfx_profiles resolved first (%s)" % famp["profile"])
	var n_prims: int = int(str((famp["prims"] as Array)[0]).trim_prefix("profile:"))
	_check(n_prims > 0, "family profile spawned primitives (%d)" % n_prims)
	var shadow := _proc(view, [{"do": "chain"}], {"vfx": "thunderbolt"})
	_check(str(shadow["profile"]) == "identity/pikachu/thunderbolt", "family profile shadows the global one of the same name")
	var other := _proc(view, [{"do": "chain"}], {"vfx": "thunderbolt", "family": "squirtle"})
	_check(str(other["profile"]) == "thunderbolt", "other families still use the global profile")
	_check(not VfxLibrary.new().has_profile("identity/pikachu/identity_pikachu"), "family profiles don't leak into the global cache")
	var missing := _proc(view, [{"do": "heal"}], {"vfx": "identity_nobody"})
	_check(str(missing["profile"]) == "" and (missing["prims"] as Array).has("plus"), "unknown vfx id -> effect-type fallback")
	# 缺字段的事件也不报错
	view.handle_event({"type": "identity_proc"})
	view.handle_event({"type": "identity_proc", "unit_id": "nobody", "effects": "zone"})
	view.handle_event({"type": "ai_decision", "unit_id": "player_0", "decision": "kite_step"})
	for i in 20:
		_tick(view)
	await _frames(2)
	view.queue_free()
	await process_frame


# ---------------------------------------------------------------- 区域

func _test_zones() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	sim.zones = [
		{"id": "z_enemy", "owner_id": "opponent_0", "side": "opponent", "position": Vector2(240, 300), "radius": 70.0, "time_left": 3.0,
			"duration": 4.0, "affects": "enemy", "vfx": "", "type": "poison"},
		{"id": "z_mine", "owner_id": "player_0", "side": "player", "position": [120.0, 420.0], "radius": 50.0, "time_left": 2.0,
			"duration": 2.0, "affects": "ally", "vfx": "", "type": ""},
	]
	_tick(view)
	await _frames(2)
	var draws: Array = view.get_zone_draws()
	_check(draws.size() == 2, "two zones drawn from the snapshot (%d)" % draws.size())
	if draws.size() == 2:
		var last: Dictionary = draws[1]
		_check(str(last["id"]) == "z_enemy" and bool(last["hostile"]), "hostile zone drawn last (on top) and flagged")
		var mine: Dictionary = draws[0]
		_check(not bool(mine["hostile"]) and bool(mine["decor"]), "own support zone is not hostile; decor in full effects")
		_check((last["color"] as Color).is_equal_approx(ArenaView.TYPE_COLORS["poison"]), "zone tinted by its type color")
		_check((mine["center"] as Vector2).is_equal_approx(view.to_display(Vector2(120, 420))), "array position accepted")
	# 对手视角：同一区域变成对我有利 / 敌方的
	view.set_viewer_side("opponent")
	_tick(view)
	await _frames(2)
	var flipped := {}
	for dd in view.get_zone_draws():
		flipped[str((dd as Dictionary)["id"])] = bool((dd as Dictionary)["hostile"])
	_check(flipped.get("z_enemy", true) == false and flipped.get("z_mine", true) == false, "opponent viewer: its own zone is not hostile (%s)" % [flipped])
	view.set_viewer_side("player")
	# 低特效：区域本体保留，装饰省略
	view.set_effect_density(0.4)
	_tick(view)
	await _frames(2)
	var low_draws: Array = view.get_zone_draws()
	_check(low_draws.size() == 2, "low effects still draws danger zones")
	var any_decor := false
	for dd in low_draws:
		any_decor = any_decor or bool((dd as Dictionary)["decor"])
	_check(not any_decor, "low effects drops zone decorations")
	view.set_effect_density(0.0)
	# 快照之间剩余时间本地递减
	var before: float = float((view.get_identity_fx().zones["z_enemy"] as Dictionary)["time_left"])
	for i in 6:
		_tick(view)
	var after: float = float((view.get_identity_fx().zones["z_enemy"] as Dictionary)["time_left"])
	_check(after < before - 0.1, "zone timer counts down between snapshots (%.2f -> %.2f)" % [before, after])
	# 从快照消失：淡出后移除
	sim.zones = [sim.zones[1]]
	_tick(view)
	_check(not view.get_zone_ids().has("z_enemy"), "zone missing from snapshot starts fading")
	for i in 15:
		_tick(view)
	_check(not view.get_identity_fx().zones.has("z_enemy"), "faded zone removed")
	# zone_spawned / zone_expired 事件（快照尚未带上时也能画）
	view.handle_event({"type": "zone_spawned", "zone": {"id": "z_ev", "owner_id": "opponent_0", "side": "opponent", "position": Vector2(300, 200),
		"radius": 60.0, "time_left": 1.0, "duration": 1.0, "affects": "enemy", "type": "fire"}})
	_tick(view)
	await _frames(2)
	_check(view.get_zone_ids().has("z_ev"), "zone_spawned shows the zone before the snapshot")
	view.handle_event({"type": "zone_expired", "zone_id": "z_ev"})
	for i in 12:
		_tick(view)
	_check(not view.get_identity_fx().zones.has("z_ev"), "zone_expired fades the zone out")
	view.queue_free()
	await process_frame
	# sim 没有 zones 字段（旧核心）：只靠事件，本地倒计时
	var plain = UiMock.new()
	plain.drain_events()
	plain.zones = null
	var v2 := _make_view(plain)
	v2.handle_event({"type": "zone_spawned", "id": "z_local", "side": "opponent", "position": Vector2(200, 200), "radius": 40.0, "time_left": 0.3, "affects": "enemy"})
	_tick(v2)
	await _frames(2)
	_check(v2.get_zone_draws().size() == 1, "event-only zone drawn without snapshot zones")
	for i in 25:
		_tick(v2)
	_check(v2.get_identity_fx().zones.is_empty(), "event-only zone expires locally")
	v2.queue_free()
	await process_frame


# ---------------------------------------------------------------- 计数 / 击退 / 瞬移

func _test_counters_knockback_blink() -> void:
	var sim = UiMock.new()
	sim.drain_events()
	var view := _make_view(sim)
	var u = sim.units["player_0"]
	u.identity_state = {"counters": {"charge": {"n": 7, "t": 1.0}, "empty": {"n": 0, "t": 0.0}}, "icd": {}, "temp": {}}
	for i in 20:
		_tick(view)
	await _frames(2)
	var pips: Array = view.get_counter_pips()
	var found: Dictionary = {}
	for row in pips:
		if str((row as Dictionary)["unit_id"]) == "player_0":
			found = row
	_check(not found.is_empty(), "counter pips drawn near the HP bar")
	if not found.is_empty():
		var list: Array = found["pips"]
		_check(list.size() == 1 and str((list[0] as Dictionary)["id"]) == "charge", "only counters with n > 0 (%s)" % [list])
		_check(int((list[0] as Dictionary)["n"]) == 7 and int((list[0] as Dictionary)["shown"]) == UnitView.COUNTER_PIPS_MAX, "pips capped at 5 visible")
	u.identity_state = {"counters": {"charge": 2}}
	_tick(view)
	await _frames(2)
	var shown2 := 0
	for row in view.get_counter_pips():
		if str((row as Dictionary)["unit_id"]) == "player_0":
			shown2 = int(((row as Dictionary)["pips"] as Array)[0]["shown"])
	_check(shown2 == 2, "plain {id: n} counters accepted (%d)" % shown2)
	u.identity_state = {}
	_tick(view)
	await _frames(2)
	var none := true
	for row in view.get_counter_pips():
		if str((row as Dictionary)["unit_id"]) == "player_0":
			none = false
	_check(none, "no pips when counters are empty")
	# 击退：目标压扁 + 拖尾
	var tv = view.get_unit_view("opponent_0")
	view.get_effect_layer().clear()
	view.handle_event({"type": "knockback", "unit_id": "player_0", "target_id": "opponent_0", "from": Vector2(240, 160), "to": Vector2(240, 110), "distance": 50.0, "duration": 0.2})
	_check(tv.squash_t > 0.0, "knockback squashes the target")
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.STREAK), "knockback streak")
	# 同一击退的 identity_proc 回退不再重复画拖尾
	view.get_effect_layer().clear()
	var e := _proc(view, [{"do": "knockback", "distance": 50}])
	_check(not (e["prims"] as Array).has("streak"), "knockback streak deduplicated with the knockback event (%s)" % [e["prims"]])
	_tick(view)
	await _frames(2)
	# 瞬移：起点残影、落点环、画面直接跳到落点
	var pv = view.get_unit_view("player_0")
	var ghosts_before: int = (view.get("_ghosts") as Array).size()
	view.get_effect_layer().clear()
	view.handle_event({"type": "blink", "unit_id": "player_0", "side": "player", "from": Vector2(240, 480), "to": Vector2(120, 400)})
	_check((view.get("_ghosts") as Array).size() == ghosts_before + 1, "blink leaves an origin ghost")
	_check(view.get_effect_layer().has_kind(EffectLayer.Kind.RING) and view.get_effect_layer().has_kind(EffectLayer.Kind.SPEEDLINES), "blink arrival ring + speed lines")
	_check(pv.position.is_equal_approx(view.to_display(Vector2(120, 400))), "blink snaps the view to the destination")
	view.handle_event({"type": "knockback"})
	view.handle_event({"type": "blink"})
	for i in 20:
		_tick(view)
	await _frames(2)
	view.queue_free()
	await process_frame


# ---------------------------------------------------------------- HUD

func _test_hud_badges() -> void:
	var hvp := SubViewport.new()
	hvp.size = Vector2i(720, 1280)
	root.add_child(hvp)
	var sim = UiMock.new()
	sim.drain_events()
	# 主战用新定位，后备一只新定位、一只保留旧职业 id（旧快照）
	sim.units["player_0"].role = "attacker"
	sim.units["player_1"].role = "defender"
	sim.units["player_2"].role = "ranged"
	sim.units["opponent_0"].role = "supporter"
	var view: Node2D = ArenaView.new()
	hvp.add_child(view)
	var hud: Control = BattleHud.new()
	hvp.add_child(hud)
	await _frames(1)
	view.setup(sim, null)
	hud.setup(sim, "player")
	hud.set_arena_view(view)
	await _frames(3)
	var badges: Array = hud.get_role_badges()
	var by_where := {}
	for b in badges:
		by_where[str((b as Dictionary)["where"]) + ":" + str((b as Dictionary)["unit_id"])] = str((b as Dictionary)["role"])
	# 8567ac4（v8 开阔战场）：1v1 顶部不再有状态卡，主战定位徽章只画在战场血条左侧（unit_view）
	var status_badges := by_where.keys().filter(func(k: String) -> bool: return k.begins_with("status_"))
	_check(status_badges.is_empty(), "1v1 header draws no status-card role badges (%s)" % [by_where])
	_check(view.get_unit_view("player_0").role == "attacker" and view.get_unit_view("opponent_0").role == "supporter", "1v1 arena HP bars carry own / rival roles")
	var swap_roles: Array = []
	for k in by_where:
		if str(k).begins_with("card_swap:"):
			swap_roles.append(by_where[k])
	_check(swap_roles.has("defender") and swap_roles.has("ranged"), "swap card target avatars carry role badges incl. old ids (%s)" % [swap_roles])
	# 画面：血条徽章（新旧 id 都能画）
	view.get_unit_view("player_0").role = "attacker"
	_check(view.get_unit_view("player_0").role == "attacker", "arena unit view reads role")
	hud.queue_free()
	view.queue_free()
	hvp.queue_free()
	await _frames(1)


func _test_team_picker() -> void:
	var picker: Control = TeamPicker.new()
	picker.setup(null, [])
	vp.add_child(picker)
	await _frames(3)
	var badges: Dictionary = picker.entry_badges
	# 0508999 起编队覆盖完整第一世代：每条进化线一个徽章
	_check(badges.size() == picker.entry_buttons.size() and badges.size() == picker.content.families.size(), "every team picker entry has a role badge (%d)" % badges.size())
	var bad: Array = []
	for fam in badges:
		var r := str((badges[fam] as Control).get("role"))
		if not IdentityData.ROLES.has(r) or r != IdentityData.family_role(str(fam)):
			bad.append("%s=%s" % [fam, r])
	_check(bad.is_empty(), "picker badges show the family UNITE role: %s" % [bad])
	_check(str((picker.slot_badges[0] as Control).get("role")) == IdentityData.family_role(str(picker.selected[0])), "team slot shows the selected family's role")
	picker.queue_free()
	await _frames(1)


# ---------------------------------------------------------------- 音效

func _test_sfx() -> void:
	var cfg := SfxPlayer.read_config_file()
	var rule: Dictionary = (cfg.get("events", {}) as Dictionary).get("identity_proc", {})
	_check(str(rule.get("sfx_from", "")) == "sfx" and str(rule.get("family_from", "")) == "family", "sfx_config maps identity_proc dynamically")
	var dfl: Dictionary = rule.get("defaults", {})
	for field in ["volume_db", "min_interval", "max_concurrent", "priority"]:
		_check(dfl.has(field), "identity_proc defaults has %s" % field)
	var known_path: String = str(((cfg.get("sounds", {}) as Dictionary).get("buff", {}) as Dictionary).get("path", ""))
	_check(known_path != "", "an existing sound path to reuse")
	var p = SfxPlayer.new()
	p.unlocked = true
	root.add_child(p)
	var calls := [0]
	p.family_sounds_provider = func(fam: String) -> Dictionary:
		calls[0] += 1
		if fam == "pikachu":
			return {"identity_pikachu": {"path": known_path, "volume_db": -6.0, "min_interval": 0.5, "max_concurrent": 1},
				"identity_missing": {"path": "res://assets/audio/identity/does_not_exist.ogg"}}
		return {}
	var ev := {"type": "identity_proc", "unit_id": "player_0", "side": "player", "family": "pikachu", "sfx": "identity_pikachu", "effects": ["chain"]}
	_check(p.resolve_event(ev, "player") == "identity/pikachu/identity_pikachu", "identity sfx resolved from the family sfx_sounds (%s)" % p.resolve_event(ev, "player"))
	_check(p.play_event(ev, "player"), "family identity sound plays")
	_check(not p.play_event(ev, "player"), "family sound honours min_interval")
	p.advance(0.6)
	# 6470faa 把 buff 换成更长的 status_buff.ogg：等上一条（max_concurrent 1）放完再测对方事件
	for i in 50:
		if p.count_active() == 0:
			break
		p.advance(0.1)
	_check(p.play_event(ev, "opponent"), "opponent's identity proc audible (not own_only)")
	var last: Array = p.history[p.history.size() - 1]
	_check(float(last[1]) < p.history[0][1], "opponent proc attenuated (%s vs %s)" % [last[1], p.history[0][1]])
	var calls_before: int = calls[0]
	p.resolve_event(ev, "player")
	_check(calls[0] == calls_before, "family sounds cached after first lookup")
	# 进化线没有 / 文件不存在 → 全局同名 → 否则静音（不告警）
	var global_ev := ev.duplicate()
	global_ev["sfx"] = "buff"
	_check(p.resolve_event(global_ev, "player") == "buff", "falls back to the global sound of the same id")
	var missing := ev.duplicate()
	missing["sfx"] = "identity_missing"
	_check(p.resolve_event(missing, "player") == "", "missing family audio file -> silent")
	var none := ev.duplicate()
	none["sfx"] = "nothing_here"
	none["family"] = "squirtle"
	_check(p.resolve_event(none, "player") == "" and not p.play_event(none, "player"), "unknown sfx -> silent")
	var empty := ev.duplicate()
	empty["sfx"] = ""
	_check(p.resolve_event(empty, "player") == "", "empty sfx -> silent")
	# own_only 语义与普通事件一致（配置可开启）
	var cfg2 := cfg.duplicate(true)
	((cfg2["events"] as Dictionary)["identity_proc"] as Dictionary)["own_only"] = true
	var p2 = SfxPlayer.new(cfg2)
	p2.family_sounds_provider = p.family_sounds_provider
	_check(p2.resolve_event(ev, "player") != "" and p2.resolve_event(ev, "opponent") == "", "own_only identity_proc only for the viewer's side")
	# 默认 provider（IdentityData）：骨架数据没有 sfx_sounds 时静音
	var p3 = SfxPlayer.new()
	var unknown_fam := ev.duplicate()
	unknown_fam["family"] = "no_such_family"
	unknown_fam["sfx"] = "identity_no_such_family"
	_check(p3.resolve_event(unknown_fam, "player") == "", "real identity data without that sound -> silent")
	p.stop_all()
	p.queue_free()
	p2.free()
	p3.free()
	await create_timer(0.2).timeout
