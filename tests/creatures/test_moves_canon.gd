extends SceneTree

# 原作招式库内容校验（data/moves_canon.json + data/i18n/moves.json）。
# 运行：godot --headless --path . -s res://tests/creatures/test_moves_canon.gd
# 检查：招式存在、learnset 有来源（版本组 + 学习方式）、学习合法性可追溯、双语 key 对齐、
# vfx_profile / sfx / 状态存在、每形态每阶段配招完整、进化确实改变配招、合并后的战斗配置与 learnset 一致。

const BattleConfig := preload("res://scripts/battle/battle_config.gd")
const BattleUnit := preload("res://scripts/battle/battle_unit.gd")
const IdentityData := preload("res://scripts/battle/identity_data.gd")

const CANON_PATH := "res://data/moves_canon.json"
const I18N_PATH := "res://data/i18n/moves.json"
const VFX_PATH := "res://data/vfx_profiles.json"
const SFX_PATH := "res://data/sfx_config.json"
const ROSTER_PATH := "res://data/roster_001_100.json"
const BASE_PATH := "res://data/battle_config.json"

const GAMES: Array[String] = ["scarlet-violet", "brilliant-diamond-shining-pearl", "sword-shield", "lets-go-pikachu-lets-go-eevee", "ultra-sun-ultra-moon"]
const METHODS: Array[String] = ["level-up", "machine", "egg", "tutor"]
const CATEGORIES: Array[String] = ["physical", "special", "status"]
const SMALL_KINDS: Array[String] = ["melee", "projectile", "status", "heal", "protect", "field"]
const PARTNER_KINDS: Array[String] = ["dash", "volley", "guard", "heal", "status", "field"]
const DAMAGE_KINDS: Array[String] = ["melee", "projectile", "signature", "dash", "volley"]
# 交接文档要求的六个样例机制（必须至少在一条可编队的 roster 进化线上出现）
const SAMPLE_MECHANICS: Array[String] = ["canon_agility", "canon_swords_dance", "canon_focus_energy", "canon_thunder_wave", "canon_protect", "canon_recover"]

var failures: Array[String] = []
var checks := 0


func _initialize() -> void:
	var canon_v: Variant = _read_json(CANON_PATH)
	_check(canon_v is Dictionary, "moves_canon.json parses")
	var i18n_v: Variant = _read_json(I18N_PATH)
	_check(i18n_v is Dictionary, "i18n/moves.json parses")
	var roster_v: Variant = _read_json(ROSTER_PATH)
	var base_v: Variant = _read_json(BASE_PATH)
	var sfx_v: Variant = _read_json(SFX_PATH)
	if not (canon_v is Dictionary and i18n_v is Dictionary and roster_v is Dictionary and base_v is Dictionary and sfx_v is Dictionary):
		_finish()
		return
	var canon: Dictionary = canon_v
	var moves: Dictionary = canon.get("moves", {})
	var learnsets: Dictionary = canon.get("learnsets", {})
	var form_games: Dictionary = canon.get("form_games", {})
	_check(int(canon.get("schema_version", 0)) == 1, "schema_version 1")
	_check(str(canon.get("source_policy", "")) != "", "source_policy present")
	_check(moves.size() > 0 and learnsets.size() > 0, "moves and learnsets present")
	var roster: Dictionary = roster_v
	var config = BattleConfig.load_default()
	_test_moves(moves, (sfx_v as Dictionary).get("sounds", {}), config, roster, base_v as Dictionary)
	_test_i18n(moves, i18n_v as Dictionary)
	_test_vfx(moves)
	_test_learnsets(moves, learnsets, form_games, roster, config)
	_test_batches(moves, learnsets, roster)
	_test_runtime_merge(learnsets, roster, config)
	_finish()


# ---------------------------------------------------------------- 招式条目

func _test_moves(moves: Dictionary, sounds: Dictionary, config, roster: Dictionary, base: Dictionary) -> void:
	var legacy: Dictionary = {}
	for id in (base.get("moves", {}) as Dictionary):
		legacy[str(id)] = true
	for id in (roster.get("moves", {}) as Dictionary):
		legacy[str(id)] = true
	for id in moves:
		var mid: String = str(id)
		var m: Dictionary = moves[id]
		# 不与旧手工 / 模板招式重名，否则会被 battle_config / roster 同名招式静默覆盖
		_check(not legacy.has(mid), "%s does not collide with legacy move ids" % mid)
		_check(mid.begins_with("canon_"), "%s uses canon_ prefix" % mid)
		var kind: String = str(m.get("kind", ""))
		_check(SMALL_KINDS.has(kind) or PARTNER_KINDS.has(kind) or kind == "signature", "%s kind '%s' known" % [mid, kind])
		var c: Dictionary = m.get("canon", {})
		for key: String in ["game", "api_id", "name_en", "name_zh", "type", "category", "summary_en", "summary_zh", "source_url"]:
			_check(str(c.get(key, "")) != "", "%s canon.%s" % [mid, key])
		_check(GAMES.has(str(c.get("game", ""))), "%s canon.game is a mainline version group" % mid)
		_check(CATEGORIES.has(str(c.get("category", ""))), "%s canon.category" % mid)
		_check(str(c.get("source_url", "")).begins_with("https://pokeapi.co/api/v2/move/"), "%s canon.source_url" % mid)
		_check("canon_" + str(c.get("api_id", "")).replace("-", "_") == mid, "%s id derived from api_id" % mid)
		_check(str(m.get("type", "")) == str(c.get("type", "")), "%s battle type equals canon type" % mid)
		_check(str(m.get("notes", "")) != "", "%s has mapping notes" % mid)
		_check(float(m.get("windup", -1.0)) >= 0.0 and float(m.get("cooldown", -1.0)) >= 0.0, "%s windup / cooldown" % mid)
		if DAMAGE_KINDS.has(kind):
			_check(float(m.get("power", 0.0)) > 0.0, "%s damaging move has power" % mid)
		if kind == "projectile" or kind == "volley":
			_check(float(m.get("projectile_speed", 0.0)) > 0.0 and float(m.get("range", 0.0)) > 0.0, "%s projectile speed / range" % mid)
		if kind == "signature":
			var shape: String = str(m.get("shape", ""))
			_check((shape == "circle" and float(m.get("radius", 0.0)) > 0.0) or (shape == "line" and float(m.get("width", 0.0)) > 0.0), "%s signature shape" % mid)
		if kind == "volley":
			_check(int(m.get("count", 0)) >= 2, "%s volley count" % mid)
		if kind == "heal":
			_check(float(m.get("heal_pct", 0.0)) > 0.0, "%s heal_pct" % mid)
		if kind == "guard":
			_check(float(m.get("shield_reduction", 0.0)) > 0.0 and float(m.get("duration", 0.0)) > 0.0, "%s guard values" % mid)
		if kind == "field":
			_check(not config.terrain(str(m.get("terrain", ""))).is_empty(), "%s terrain exists" % mid)
		if kind == "status" or kind == "protect":
			_check(str(m.get("status", "")) != "", "%s status move names a status" % mid)
		var st: String = str(m.get("status", ""))
		if st != "":
			_check(not config.status_def(st).is_empty(), "%s status '%s' defined in battle config" % [mid, st])
			_check(["self", "ally", "enemy", "area_enemy", "area_ally"].has(str(m.get("status_target", ""))), "%s status_target" % mid)
		var sfx: String = str(m.get("sfx", ""))
		_check(sfx != "" and sounds.has(sfx), "%s sfx '%s' exists" % [mid, sfx])
		_check(str(m.get("vfx_profile", "")) != "", "%s vfx_profile non-empty" % mid)
		var learners: Dictionary = m.get("learners", {})
		_check(not learners.is_empty(), "%s has legal learners" % mid)


# ---------------------------------------------------------------- 双语词条

func _test_i18n(moves: Dictionary, tables: Dictionary) -> void:
	var en: Dictionary = tables.get("en", {})
	var zh: Dictionary = tables.get("zh_CN", {})
	_check(tables.size() == 2 and not en.is_empty(), "moves.json has en and zh_CN")
	var en_keys: Array = en.keys()
	var zh_keys: Array = zh.keys()
	en_keys.sort()
	zh_keys.sort()
	_check(en_keys == zh_keys, "moves.json en / zh_CN keys aligned")
	var expected: Dictionary = {}
	for id in moves:
		var mid: String = str(id)
		var c: Dictionary = (moves[id] as Dictionary).get("canon", {})
		for key: String in ["move." + mid, "move.%s.desc" % mid, "move.%s.canon" % mid]:
			expected[key] = true
			_check(str(en.get(key, "")).strip_edges() != "" and str(zh.get(key, "")).strip_edges() != "", "i18n %s in both languages" % key)
		_check(str(zh.get("move." + mid, "")) == str(c.get("name_zh", "")), "%s zh name equals canon name_zh" % mid)
		_check(str(en.get("move." + mid, "")) == str(c.get("name_en", "")), "%s en name equals canon name_en" % mid)
		_check(str(zh.get("move.%s.canon" % mid, "")) == str(c.get("summary_zh", "")), "%s zh canon summary matches data" % mid)
	# Curated forms add a small set of later Pokédex moves to this same language table.
	var curated_v: Variant = _read_json("res://data/curated_moves.json")
	if curated_v is Dictionary:
		var curated_moves: Dictionary = (curated_v as Dictionary).get("moves", {})
		for id in curated_moves:
			var mid: String = str(id)
			for key in ["move." + mid, "move.%s.desc" % mid]:
				expected[key] = true
				_check(str(en.get(key, "")).strip_edges() != "" and str(zh.get(key, "")).strip_edges() != "", "curated i18n %s in both languages" % key)
			var canon_key := "move.%s.canon" % mid
			if en.has(canon_key) or zh.has(canon_key):
				expected[canon_key] = true
				_check(str(en.get(canon_key, "")).strip_edges() != "" and str(zh.get(canon_key, "")).strip_edges() != "", "curated i18n %s in both languages" % canon_key)
	for key in en_keys:
		_check(expected.has(str(key)), "moves.json key %s belongs to a canon move" % key)


# ---------------------------------------------------------------- 特效 profile

func _test_vfx(moves: Dictionary) -> void:
	# 同属性不同招式不能共用同一 profile
	var owner: Dictionary = {}
	for id in moves:
		var m: Dictionary = moves[id]
		var key: String = "%s/%s" % [str(m.get("type", "")), str(m.get("vfx_profile", ""))]
		_check(not owner.has(key), "%s vfx_profile not shared with same-type move %s" % [id, str(owner.get(key, ""))])
		owner[key] = str(id)
	if not FileAccess.file_exists(VFX_PATH):
		print("test_moves_canon: %s 不存在，跳过 vfx_profile 存在性检查（表现方补齐后自动启用）" % VFX_PATH)
		return
	var vfx_v: Variant = _read_json(VFX_PATH)
	_check(vfx_v is Dictionary, "vfx_profiles.json parses")
	if not vfx_v is Dictionary:
		return
	var profiles: Dictionary = (vfx_v as Dictionary).get("profiles", {})
	var missing: Array[String] = []
	for id in moves:
		var pid: String = str((moves[id] as Dictionary).get("vfx_profile", ""))
		if not profiles.has(pid):
			missing.append(pid)
	missing.sort()
	_check(missing.is_empty(), "vfx_profiles.json defines every canon vfx_profile (missing %d: %s)" % [missing.size(), ", ".join(missing)])


# ---------------------------------------------------------------- learnset：完整、合法、可追溯

func _test_learnsets(moves: Dictionary, learnsets: Dictionary, form_games: Dictionary, roster: Dictionary, config) -> void:
	var forms_by_family: Dictionary = {}
	var form_info: Dictionary = {}
	for f in roster.get("forms", []):
		var fd: Dictionary = f
		form_info[str(fd["id"])] = fd
		var fam: String = str(fd.get("family_id", ""))
		if not forms_by_family.has(fam):
			forms_by_family[fam] = {}
		(forms_by_family[fam] as Dictionary)[int(fd.get("stage", 0))] = str(fd["id"])
	_check(form_games.size() == form_info.size(), "form_games covers all %d forms" % form_info.size())
	for fid in form_info:
		_check(GAMES.has(str(form_games.get(fid, ""))), "%s has a source version group" % fid)
	# This source file intentionally audits the authored first-100 canon batch.
	for fam in forms_by_family:
		_check(learnsets.has(fam), "%s has a canon learnset" % fam)
	var used: Dictionary = {}
	for fam in learnsets:
		var family: String = str(fam)
		_check(forms_by_family.has(family), "%s learnset family exists in roster" % family)
		if not forms_by_family.has(family):
			continue
		var stage_forms: Dictionary = forms_by_family[family]
		var ls: Dictionary = learnsets[fam]
		_check(ls.size() == stage_forms.size(), "%s learnset covers every stage (%d/%d)" % [family, ls.size(), stage_forms.size()])
		var prev: Dictionary = {}
		for stage in range(1, stage_forms.size() + 1):
			var key: String = str(stage)
			_check(ls.has(key), "%s stage %d entry" % [family, stage])
			if not ls.has(key):
				continue
			var e: Dictionary = ls[key]
			var form: String = str(stage_forms[stage])
			var label: String = "%s/%s" % [family, form]
			_check(str(e.get("form", "")) == form, "%s entry form matches roster" % label)
			var small: Array = e.get("moves", [])
			_check(small.size() == 2 and str(small[0]) != str(small[1]), "%s two distinct small moves" % label)
			var sig: String = str(e.get("signature", ""))
			var partner: String = str(e.get("partner_skill", ""))
			var attack_kinds: Array[String] = []
			for mv in small:
				var mid: String = str(mv)
				_check(moves.has(mid), "%s small move %s exists" % [label, mid])
				var kind: String = str((moves.get(mid, {}) as Dictionary).get("kind", ""))
				_check(SMALL_KINDS.has(kind), "%s small move %s kind %s usable by unit AI" % [label, mid, kind])
				if kind == "melee" or kind == "projectile":
					_check(not attack_kinds.has(kind), "%s does not carry two %s small moves (AI uses one per kind)" % [label, kind])
					attack_kinds.append(kind)
			_check(not attack_kinds.is_empty(), "%s has at least one damaging small move" % label)
			_check(str((moves.get(sig, {}) as Dictionary).get("kind", "")) == "signature", "%s signature %s is a signature move" % [label, sig])
			_check(PARTNER_KINDS.has(str((moves.get(partner, {}) as Dictionary).get("kind", ""))), "%s partner skill %s kind usable by partner AI" % [label, partner])
			# 来源：版本组 + 学习方式；合法性与 moves.*.learners 交叉核对
			var src: Dictionary = e.get("source", {})
			var game: String = str(src.get("game", ""))
			_check(GAMES.has(game) and game == str(form_games.get(form, "")), "%s source game %s matches form_games" % [label, game])
			_check(str(src.get("api", "")).ends_with("/pokemon/" + form), "%s source api url" % label)
			var methods: Dictionary = src.get("methods", {})
			var refs: Array = small.duplicate()
			refs.append(sig)
			refs.append(partner)
			for r in refs:
				var mid2: String = str(r)
				used[mid2] = true
				_check(methods.has(mid2), "%s source lists learn method for %s" % [label, mid2])
				if not methods.has(mid2) or not moves.has(mid2):
					continue
				var me: Dictionary = methods[mid2]
				var method: String = str(me.get("method", ""))
				var learners: Dictionary = (moves[mid2] as Dictionary).get("learners", {})
				if method == "pre-evolution":
					var from_form: String = str(me.get("from_form", ""))
					var from_info: Dictionary = form_info.get(from_form, {})
					_check(str(from_info.get("family_id", "")) == family and int(from_info.get("stage", 99)) < stage, "%s %s inherited from an earlier stage (%s)" % [label, mid2, from_form])
					_check(learners.get(from_form, "") == str(me.get("from_method", "")) and METHODS.has(str(me.get("from_method", ""))), "%s %s legal for pre-evolution %s" % [label, mid2, from_form])
				else:
					_check(METHODS.has(method), "%s %s method '%s' valid" % [label, mid2, method])
					_check(str(learners.get(form, "")) == method, "%s legally learns %s by %s" % [label, mid2, method])
			# 进化必须改变指定技能、绝招或伙伴技之一
			if not prev.is_empty():
				var a: Array = (prev.get("moves", []) as Array).duplicate()
				var b: Array = small.duplicate()
				a.sort()
				b.sort()
				var same: bool = a == b and str(prev.get("signature", "")) == sig and str(prev.get("partner_skill", "")) == partner
				_check(not same, "%s evolution changes small moves, signature or partner skill" % label)
			prev = e
	for id in moves:
		_check(used.has(str(id)), "%s is used by at least one learnset" % id)


# ---------------------------------------------------------------- 批次与样例机制

func _test_batches(moves: Dictionary, learnsets: Dictionary, roster: Dictionary) -> void:
	var batch1_moves := 0
	for id in moves:
		var b: int = int((moves[id] as Dictionary).get("batch", 0))
		_check(b == 1 or b == 2, "%s batch 1 or 2" % id)
		if b == 1:
			batch1_moves += 1
	_check(batch1_moves >= 20 and batch1_moves <= 30, "batch 1 has 20–30 moves (%d)" % batch1_moves)
	var batch1_families := 0
	var roster_families: Dictionary = roster.get("creatures", {})
	for fam in learnsets:
		if int(((learnsets[fam] as Dictionary).get("1", {}) as Dictionary).get("batch", 0)) == 1:
			batch1_families += 1
			# 第一批必须是运行时会被 learnset 覆盖的 roster 进化线（四只手工配置不被覆盖，无法试玩）
			_check(roster_families.has(fam), "batch 1 family %s is a roster family (playable with canon moves)" % fam)
	_check(batch1_families >= 12 and batch1_families <= 15, "batch 1 wires 12–15 families (%d)" % batch1_families)
	for mech: String in SAMPLE_MECHANICS:
		_check(moves.has(mech) and int((moves.get(mech, {}) as Dictionary).get("batch", 0)) == 1, "%s is a batch 1 move" % mech)
		var playable := false
		for fam in learnsets:
			if not roster_families.has(fam):
				continue
			for st in learnsets[fam]:
				var e: Dictionary = (learnsets[fam] as Dictionary)[st]
				if (e.get("moves", []) as Array).has(mech) or str(e.get("partner_skill", "")) == mech:
					playable = true
		_check(playable, "%s playable on at least one roster family" % mech)


# ---------------------------------------------------------------- 合并后的战斗配置与 learnset 一致

func _test_runtime_merge(learnsets: Dictionary, roster: Dictionary, config) -> void:
	if config.move("canon_tackle").is_empty():
		print("test_moves_canon: 战斗配置尚未合并 moves_canon.json，跳过运行时配招一致性检查")
		return
	if "merge_issues" in config:
		var issues: Array = config.get("merge_issues")
		_check(issues.is_empty(), "battle config merged moves_canon without issues: %s" % [issues])
	var roster_families: Dictionary = roster.get("creatures", {})
	for fam in roster_families:
		if not learnsets.has(fam):
			continue
		var creature: Dictionary = config.creature(str(fam))
		var unit := BattleUnit.new()
		unit.setup("canon_test", "player", 0, str(fam), creature)
		for st in learnsets[fam]:
			var stage: int = int(str(st))
			var e: Dictionary = (learnsets[fam] as Dictionary)[st]
			# v7：个性层（data/identity）显式覆盖配招 / 绝招 / 伙伴技或派生变体的形态不再等于 learnset（合并顺序 canon → roster → battle_config → identity）
			var form_e: Dictionary = IdentityData.form_entry(str(fam), stage)
			if form_e.has("moves") or form_e.has("signature") or form_e.has("partner_skill") or form_e.has("move_tuning"):
				continue
			unit.apply_stage(creature, stage)
			var want: Array = e.get("moves", [])
			var got: Array = []
			for mid in unit.move_ids:
				got.append(str(mid))
			_check(got == want, "%s stage %d runtime moves %s == learnset %s" % [fam, stage, got, want])
			_check(unit.signature_move_id == str(e.get("signature", "")), "%s stage %d runtime signature" % [fam, stage])
			_check(unit.partner_skill_id == str(e.get("partner_skill", "")), "%s stage %d runtime partner skill" % [fam, stage])


# ---------------------------------------------------------------- 工具

func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return null
	return json.data


func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)


func _finish() -> void:
	if failures.is_empty():
		print("test_moves_canon: OK (%d checks)" % checks)
		quit(0)
	else:
		for failure: String in failures:
			printerr("FAIL: " + failure)
		print("test_moves_canon: %d FAILED of %d checks" % [failures.size(), checks])
		quit(1)
