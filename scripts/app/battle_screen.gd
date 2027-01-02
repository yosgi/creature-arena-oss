extends Control

# Battle screen: connects one session (solo_session.gd or remote_session.gd) to ArenaView, BattleHud and the sound player.
# app_main updates the session; this screen drains its events every frame and passes them on.
#
# Remote sessions turn on interpolation in the view, except while a co-op lane runs on this machine.
# Events older than SFX_STALE_SECONDS (back from the background, after a reconnect) update the picture without sound.
# Settings opened from here do not pause the battle.
# Extra UI: the challenge strip, co-op rewards, the support panel of a deciding battle and the VS intro. Rewards appear only
# after the progress service has stored them. The session supplies all texts.
# Usage: set sfx if wanted, add_child, then setup(session, sprites).

const ArenaView := preload("res://scripts/view/arena_view.gd")
const BattleTicker := preload("res://scripts/ui/battle_ticker.gd")
const BattleHud := preload("res://scripts/ui/battle_hud.gd")
const SaveDialogs := preload("res://scripts/app/save_dialogs.gd")
const FormIcons := preload("res://scripts/progress/form_icons.gd")
const TrainingControls := preload("res://scripts/app/training_controls.gd")
const Loc := preload("res://scripts/i18n/loc.gd")
const UiStyle := preload("res://scripts/app/ui_style.gd")
const RemoteSession := preload("res://scripts/app/remote_session.gd")

signal settings_requested()
signal match_started()
signal match_result(result: String, fresh: bool)
signal music_cue(kind: String)
signal next_opponent_requested()

const BACKGROUND := Color("102225")
const SFX_STALE_SECONDS := 0.75

# Tests may replace the view and the HUD.
var view_factory: Callable
var hud_factory: Callable

var session = null
var sprites = null
var arena_view = null           # ArenaView
var hud = null                  # BattleHud
var training_controls: Control = null
var ticker: BattleTicker
var sfx = null                  # sfx_player.gd, or null for a silent battle
var diagnostic_sink: Callable   # (kind, detail); reports only abnormally large ordinary attacks
var tutorial_steps := 7
var tutorial_step_sink: Callable
# Strip above the arena and co-op reward panel.
var coop_strip: Label = null
# Deciding battle, eliminated player only: balls, shield and own creatures as partners.
var support_panel: PanelContainer = null
var support_balls_label: Label = null
var support_row: BoxContainer = null
var support_shield_button: Button = null
var support_guest_buttons: Array[Button] = []
var _support_guest_ids: Array[String] = []
var _support_refresh_left := 0.0
var reward_panel: PanelContainer = null
var reward_label: Label = null
var reward_retry_button: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func setup(p_session, p_sprites) -> void:
	session = p_session
	sprites = p_sprites
	arena_view = view_factory.call() if view_factory.is_valid() else ArenaView.new()
	arena_view.name = "ArenaView"
	add_child(arena_view)
	if "quiet_combat_text" in arena_view:
		arena_view.quiet_combat_text = true
	ticker = BattleTicker.new()
	add_child(ticker)
	resized.connect(_fit_ticker)
	_fit_ticker()
	if arena_view.has_signal("sfx_cue"):
		arena_view.connect("sfx_cue", _on_view_sfx_cue)
	if session.has_method("is_training") and session.is_training():
		var controls := TrainingControls.new()
		training_controls = controls
		controls.session = session
		controls.field_changed.connect(_on_layout_changed)
		controls.ui_sound.connect(_on_hud_ui_sound)
		add_child(controls)
		session.sim_changed.connect(_bind_sim)
		_bind_sim()
		return
	hud = hud_factory.call() if hud_factory.is_valid() else BattleHud.new()
	hud.name = "BattleHud"
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	hud.card_play_requested.connect(_on_card_play_requested)
	if hud.has_signal("team_ping_requested"):
		hud.team_ping_requested.connect(_on_team_ping_requested)
	if hud.has_signal("tutorial_step_completed") and tutorial_step_sink.is_valid():
		hud.tutorial_step_completed.connect(_on_tutorial_step_completed)
	hud.restart_requested.connect(_on_restart_requested)
	if hud.has_signal("next_opponent_requested"):
		hud.next_opponent_requested.connect(_on_next_opponent_requested)
	hud.exit_requested.connect(_on_exit_requested)
	hud.layout_changed.connect(_on_layout_changed)
	# Older HUDs and test stand-ins do not have these signals.
	if hud.has_signal("ui_sound"):
		hud.connect("ui_sound", _on_hud_ui_sound)
	if hud.has_signal("feed_posted"):
		hud.feed_posted.connect(_on_feed_posted)
	if hud.has_signal("settings_requested"):
		hud.connect("settings_requested", _on_hud_settings_requested)
	session.sim_changed.connect(_bind_sim)
	session.banner_changed.connect(_on_banner_changed)
	if session.has_signal("rematch_rejected"):
		session.connect("rematch_rejected", _on_rematch_rejected)
	if session.has_signal("team_ping_received"):
		session.team_ping_received.connect(_on_team_ping_received)
	if session.has_signal("reconnect_summary"):
		session.reconnect_summary.connect(_on_reconnect_summary)
	if _is_coop():
		_build_coop_ui()
		if session.has_signal("coop_reward_changed"):
			session.connect("coop_reward_changed", _refresh_coop_ui)
		if session.has_signal("support_rejected"):
			session.connect("support_rejected", _on_support_rejected)
	_bind_sim()


func _enter_tree() -> void:
	Loc.subscribe(_on_locale_changed)


func _exit_tree() -> void:
	Loc.unsubscribe(_on_locale_changed)
	# The session outlives this screen across solo matches and co-op rounds.
	# Remove every callback before freeing the texture-heavy arena and HUD.
	if session != null:
		for entry in [{"signal": "sim_changed", "callback": _bind_sim},
			{"signal": "banner_changed", "callback": _on_banner_changed},
			{"signal": "rematch_rejected", "callback": _on_rematch_rejected},
			{"signal": "team_ping_received", "callback": _on_team_ping_received},
			{"signal": "reconnect_summary", "callback": _on_reconnect_summary},
			{"signal": "coop_reward_changed", "callback": _refresh_coop_ui},
			{"signal": "support_rejected", "callback": _on_support_rejected}]:
			var signal_name: String = entry["signal"]
			var callback: Callable = entry["callback"]
			if session.has_signal(signal_name) and session.is_connected(signal_name, callback):
				session.disconnect(signal_name, callback)
	if sprites != null and sprites.has_method("clear_cache"):
		sprites.clear_cache()


func _on_team_ping_requested(kind: String) -> void:
	if session != null and session.has_method("send_team_ping"):
		if session.send_team_ping(kind) and hud != null and hud.has_method("show_team_ping_sent"):
			hud.show_team_ping_sent(kind)


func _on_tutorial_step_completed(bit: int) -> void:
	if tutorial_step_sink.is_valid():
		tutorial_step_sink.call(bit)


func _on_next_opponent_requested() -> void:
	next_opponent_requested.emit()


func _on_team_ping_received(_seat: String, kind: String) -> void:
	if hud != null and hud.has_method("show_team_ping"):
		hud.show_team_ping(kind)


func _on_reconnect_summary(info: Dictionary) -> void:
	if hud != null and hud.has_method("show_reconnect_summary"):
		hud.show_reconnect_summary(info)


func _process(delta: float) -> void:
	_dispatch_events()
	_update_support_panel(delta)
	_update_vs_intro()
	_sync_view_mode()
	if hud != null and hud.has_method("get_ticker_hint"):
		ticker.set_hint(hud.get_ticker_hint(), hud.is_dragging())


# A co-op lane that runs here is stepped locally, so the view follows it directly as in solo play.
# Interpolation returns when the server takes the lane back.
func _sync_view_mode() -> void:
	if arena_view == null or session == null or not session.is_remote():
		return
	if not "remote_mode" in arena_view:
		return
	var want: bool = not _lane_local()
	if arena_view.get("remote_mode") != want:
		arena_view.set_remote_mode(want)


func _lane_local() -> bool:
	return session != null and session.has_method("is_lane_local") and bool(session.is_lane_local())


# The server holds the battle during the intro, so the session owns the remaining time.
func _update_vs_intro() -> void:
	if hud == null or not hud.has_method("set_vs_intro") or not _is_coop() or not session.has_method("get_intro_left"):
		return
	var left: float = float(session.get_intro_left())
	if left > 0.0:
		hud.set_vs_intro(session.get_vs_info(), left)
	elif float(hud.get_vs_intro_left()) > 0.0:
		hud.set_vs_intro({}, 0.0)


# Refresh texts only; the battle, hand and room are not touched.
func _on_locale_changed(_locale: String) -> void:
	if hud != null and session != null:
		hud.set_status_banner(str(session.get_banner()))
	if training_controls != null:
		training_controls.refresh()
	_refresh_coop_ui()


# A new battle: rebuild the view and the HUD.
func _bind_sim() -> void:
	if session == null or session.sim == null:
		return
	# A rematch can have a new roster while this room screen remains open.
	# Old views still hold their frames until arena_view.setup replaces them.
	if sprites != null and sprites.has_method("clear_cache"):
		sprites.clear_cache()
	ticker.clear()
	var sim = session.sim
	var side: String = str(session.viewer_side)
	var remote: bool = session.is_remote()
	arena_view.set_viewer_side(side)
	arena_view.set_remote_mode(remote and not _lane_local())
	if sfx != null and "move_type_provider" in sfx:
		sfx.move_type_provider = _move_type_of
	arena_view.setup(sim, sprites)
	if training_controls != null:
		arena_view.set_field_rect(training_controls.field_rect())
		training_controls.refresh()
		match_started.emit()
		return
	hud.setup(sim, side)
	if hud.has_method("set_tutorial_steps"):
		hud.set_tutorial_steps(tutorial_steps, _is_pve())
	hud.set_arena_view(arena_view)
	_apply_result_actions(remote)
	arena_view.set_field_rect(hud.get_field_rect())
	hud.set_status_banner(str(session.get_banner()))
	_layout_coop_ui(hud.get_field_rect())
	_refresh_coop_ui()
	match_started.emit()


func _dispatch_events() -> void:
	if session == null or session.sim == null:
		return
	var events: Array = session.drain_events()
	if events.is_empty():
		return
	var now: float = float(session.sim.elapsed) if "elapsed" in session.sim else 0.0
	var side: String = str(session.viewer_side)
	for ev in events:
		arena_view.handle_event(ev)
		if hud != null:
			hud.handle_event(ev)
		if ev is Dictionary:
			if _sfx_fresh(ev, now):
				ticker.handle_combat_event(ev, session.sim, side)
			_log_large_basic_hit(ev as Dictionary)
			_support_feedback(ev as Dictionary)
		if sfx != null and ev is Dictionary and _sfx_fresh(ev as Dictionary, now):
			sfx.play_event(_sfx_event(ev as Dictionary, side), side)
		if ev is Dictionary and _sfx_fresh(ev as Dictionary, now):
			match str((ev as Dictionary).get("type", "")):
				"signature_telegraph":
					music_cue.emit("charge")
				"signature_resolved":
					music_cue.emit("impact")
				"signature_cancelled":
					music_cue.emit("cancel")
		if ev is Dictionary and str((ev as Dictionary).get("type", "")) == "battle_ended":
			var result_ev := _sfx_event(ev as Dictionary, side)
			var winner: String = str(result_ev.get("winner", ""))
			match_result.emit("draw" if winner in ["", "draw"] or str(result_ev.get("reason", "")) == "driven_off" else "victory" if winner == side else "defeat", _sfx_fresh(ev as Dictionary, now))
			if session.has_method("is_pve") and session.is_pve() and "last_outcome" in session:
				var reward: Dictionary = session.last_outcome
				if reward.get("ok", false) and reward.get("mark_gained", false):
					_show_adventure_rewards(reward)


func _show_adventure_rewards(reward: Dictionary) -> void:
	# After the last blow and the fall, or sooner when the player taps through them.
	while is_inside_tree() and hud != null and hud.is_overlay_visible() and hud.get_result_intro_progress() < 1.0:
		await get_tree().process_frame
	if not is_inside_tree() or session == null or session.run_id != reward["run_id"]:
		return
	var progress = session.progress
	var dlg := SaveDialogs.new()
	dlg.z_index = 4
	add_child(dlg)
	dlg.ui_sound.connect(_on_hud_ui_sound)
	dlg.closed.connect(func(): progress.acknowledge_rewards([reward["source_id"]]))
	dlg.show_adventure_reward(progress, FormIcons.new(), reward)


func _fit_ticker() -> void:
	ticker.fit(size)


func _on_feed_posted(ref: Dictionary, color: Color, priority: int) -> void:
	var key := str(ref.get("loc", ""))
	if key in ["battle.feed.skill", "battle.feed.rival_skill", "battle.feed.status", "battle.feed.rival_status",
		"battle.feed.sig_charging", "battle.feed.mate_sig_charging", "battle.feed.rival_sig_charging"]:
		return
	ticker.post(ref, color, priority)


func _log_large_basic_hit(ev: Dictionary) -> void:
	if training_controls != null or not diagnostic_sink.is_valid() or str(ev.get("type", "")) != "damage" or int(ev.get("amount", 0)) < 140:
		return
	var sim = session.sim
	var move_id := str(ev.get("move_id", ""))
	var move: Dictionary = sim.config.move(move_id)
	if str(move.get("kind", "")) not in ["melee", "projectile", "dash", "volley"]:
		return
	var source = sim.units.get(str(ev.get("source_id", "")))
	var target = sim.units.get(str(ev.get("target_id", "")))
	if source == null or target == null:
		return
	diagnostic_sink.call("large-basic-hit", JSON.stringify({
		"move": move_id, "amount": int(ev["amount"]), "source": source.form_id,
		"target": target.form_id, "target_hp": int(ev.get("hp", 0)),
		"attack": sim.effective_attack(source), "defense": sim.effective_defense(target),
		"source_status": source.statuses.keys(), "target_status": target.statuses.keys(),
		"critical": bool(ev.get("critical", false)), "terrain": str(sim.terrain)
	}))


# Cues without a time count as fresh.
func _on_view_sfx_cue(ev: Dictionary) -> void:
	if sfx == null or session == null or session.sim == null:
		return
	var now: float = float(session.sim.elapsed) if "elapsed" in session.sim else 0.0
	if _sfx_fresh(ev, now):
		sfx.play_event(ev, str(session.viewer_side))


# "" when the battle config does not have the move.
func _move_type_of(move_id: String) -> String:
	if session == null or session.sim == null or not ("config" in session.sim):
		return ""
	var cfg = session.sim.config
	if cfg == null or not cfg.has_method("move"):
		return ""
	var mv: Variant = cfg.move(move_id)
	return str((mv as Dictionary).get("type", "")) if mv is Dictionary else ""


# Sound rules compare battle_ended.winner with the viewer's side, but in 2v2 the winner is a team id. For a win of the viewer's
# team the copy passed to the sound player gets the viewer's side as winner.
func _sfx_event(ev: Dictionary, side: String) -> Dictionary:
	if str(ev.get("type", "")) != "battle_ended":
		return ev
	var wt: Variant = ev.get("winner_team", "")
	if not wt is String or str(wt) == "" or str(wt) == "draw":
		return ev
	var my_team := _viewer_team(side)
	if my_team == "":
		return ev
	var out := ev.duplicate()
	out["winner"] = side if str(wt) == my_team else str(wt)
	return out


func _viewer_team(side: String) -> String:
	if session == null:
		return ""
	var s = session.sim
	if s != null and s.has_method("team_of"):
		var t: Variant = s.team_of(side)
		if t is String and str(t) != "":
			return str(t)
	if session.has_method("get_my_team"):
		return str(session.get_my_team())
	return ""


# Events without a timestamp count as fresh.
static func _sfx_fresh(ev: Dictionary, now: float) -> bool:
	if not ev.has("time"):
		return true
	return now - float(ev["time"]) <= SFX_STALE_SECONDS


# Solo: rematch and menu. Remote: rematch vote and leave.
func _apply_result_actions(remote: bool) -> void:
	if hud.has_method("set_result_actions"):
		var mode := "coop" if _is_coop() else "duo" if remote else "solo"
		hud.call("set_result_actions", mode)


func _on_card_play_requested(card_id: String, target: Dictionary) -> void:
	session.play_card(card_id, target)
	# A solo play produces its events at once; dispatch them in the same frame.
	_dispatch_events()


func _on_restart_requested() -> void:
	session.rematch()


# Calling set_result_actions again clears the vote, so the button can be pressed again.
func _on_rematch_rejected(_reason: String) -> void:
	if hud != null and session != null:
		_apply_result_actions(session.is_remote())


func _on_exit_requested() -> void:
	session.leave()


func _on_hud_ui_sound(ui_id: String) -> void:
	if sfx != null:
		sfx.play_ui(ui_id)


func _on_hud_settings_requested() -> void:
	settings_requested.emit()


func _on_layout_changed(field_rect: Rect2) -> void:
	if arena_view != null:
		arena_view.set_field_rect(field_rect)
	_layout_coop_ui(field_rect)


# --- Top strip and co-op ---

func _is_coop() -> bool:
	return session != null and session.has_method("is_coop") and bool(session.is_coop())


func _is_pve() -> bool:
	return session != null and session.has_method("pve_strip_text") and session.has_method("is_pve") and bool(session.is_pve())


func _build_coop_ui() -> void:
	_build_strip()
	reward_panel = UiStyle.make_panel()
	reward_panel.name = "CoopReward"
	reward_panel.visible = false
	add_child(reward_panel)
	var v := UiStyle.make_vbox(8)
	reward_panel.add_child(v)
	reward_label = UiStyle.make_label("", 24, UiStyle.WHITE)
	v.add_child(reward_label)
	reward_retry_button = UiStyle.make_button("", UiStyle.GOLD, 26, 84.0)
	reward_retry_button.name = "CoopRewardRetry"
	reward_retry_button.pressed.connect(_on_reward_retry_pressed)
	v.add_child(reward_retry_button)
	_build_support_panel()


func _build_support_panel() -> void:
	support_panel = UiStyle.make_panel()
	support_panel.name = "CoopSupport"
	support_panel.visible = false
	add_child(support_panel)
	var v := UiStyle.make_vbox(6)
	support_panel.add_child(v)
	support_balls_label = UiStyle.make_label("", 22, UiStyle.GOLD)
	v.add_child(support_balls_label)
	support_row = BoxContainer.new()
	support_row.add_theme_constant_override("separation", 8)
	v.add_child(support_row)
	support_shield_button = UiStyle.make_button("", UiStyle.GOLD, 22, 72.0)
	support_shield_button.name = "SupportShield"
	support_shield_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	support_shield_button.pressed.connect(func() -> void: session.send_support("shield"))
	support_row.add_child(support_shield_button)
	support_guest_buttons.clear()
	for i in 3:
		var b := UiStyle.make_button("", UiStyle.GREEN, 22, 72.0)
		b.name = "SupportGuest%d" % i
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.clip_text = true
		b.pressed.connect(_on_support_guest_pressed.bind(i))
		support_row.add_child(b)
		support_guest_buttons.append(b)


# Covers the hand area, because a spectator has no cards. Refreshed about every 0.1 s.
func _update_support_panel(delta: float) -> void:
	if support_panel == null or session == null or not session.has_method("is_supporting"):
		return
	var on: bool = bool(session.is_supporting()) and (hud == null or not hud.has_method("get_vs_intro_left") or float(hud.get_vs_intro_left()) <= 0.0)
	if support_panel.visible != on:
		support_panel.visible = on
		_support_refresh_left = 0.0
	if not on:
		return
	_support_refresh_left -= delta
	if _support_refresh_left > 0.0:
		return
	_support_refresh_left = 0.1
	var st: Dictionary = session.get_support_state()
	support_balls_label.text = Loc.t("battle.support.title") + "  ·  " + Loc.t("battle.support.balls", {"n": int(st.get("pokeballs", 0)), "max": int(st.get("max", 5))})
	support_shield_button.text = Loc.t("battle.support.shield")
	support_shield_button.disabled = not bool(session.can_send_support("shield").get("ok", false))
	var guests: Array = session.get_support_guests()
	_support_guest_ids.clear()
	for i in support_guest_buttons.size():
		var b: Button = support_guest_buttons[i]
		b.visible = i < guests.size()
		if i >= guests.size():
			continue
		var g: Dictionary = guests[i]
		_support_guest_ids.append(str(g["unit_id"]))
		var pname := str(session.roster_text([str(g["creature_id"])]))
		if not bool(g["alive"]):
			b.text = Loc.t("battle.support.down", {"name": pname})
		elif bool(g["on_field"]):
			b.text = Loc.t("battle.support.on_field", {"name": pname})
		elif float(g["cooldown"]) > 0.0:
			b.text = Loc.t("battle.support.cooldown", {"name": pname, "s": ceili(float(g["cooldown"]))})
		else:
			b.text = Loc.t("battle.support.partner", {"name": pname})
		b.disabled = not bool(session.can_send_support("partner", str(g["unit_id"])).get("ok", false))
	var field: Rect2 = hud.get_field_rect() if hud != null else Rect2(Vector2.ZERO, size)
	var s := maxf(0.5, minf(size.x / 720.0, size.y / 1280.0)) if size.x > 0.0 else 1.0
	var pad := 16.0 * s
	var hand: Rect2 = hud.get_hand_area() if hud != null and hud.has_method("get_hand_area") else Rect2(Vector2.ZERO, size)
	# Below each other in the narrow card column of a wide window.
	support_row.vertical = hand.size.y > hand.size.x
	support_panel.size = Vector2(maxf(100.0, hand.size.x - pad * 2.0), 0)
	support_panel.custom_minimum_size = support_panel.size
	var top: float = float(hud.get_bottom_free_top()) if hud != null and hud.has_method("get_bottom_free_top") else field.end.y + 8.0 * s
	support_panel.position = Vector2(hand.position.x + pad, top)


func _on_support_guest_pressed(i: int) -> void:
	if i < _support_guest_ids.size():
		session.send_support("partner", _support_guest_ids[i])


func _on_support_rejected(reason: String) -> void:
	if hud != null and hud.has_method("show_support_feedback"):
		var key := "battle.support.reason." + reason
		hud.show_support_feedback("battle.support.failed", {"reason": Loc.t(key if Loc.has_key(key) else "battle.support.reason.rejected")}, false)


# The surviving player learns what the teammate did; the supporter sees feedback on their own action.
func _support_feedback(ev: Dictionary) -> void:
	var type := str(ev.get("type", ""))
	if (type != "support_used" and type != "support_failed") or hud == null or not hud.has_method("show_support_feedback"):
		return
	var supporting: bool = session.has_method("is_supporting") and bool(session.is_supporting())
	var pname := ""
	var uid := str(ev.get("unit_id", ""))
	if uid != "" and session.sim != null and session.sim.units.has(uid):
		pname = str(session.roster_text([str(session.sim.units[uid].creature_id)]))
	if type == "support_failed":
		if supporting:
			_on_support_rejected(str(ev.get("reason", "rejected")))
		return
	var kind := str(ev.get("kind", ""))
	if supporting:
		hud.show_support_feedback("battle.support.sent_" + kind, {"name": pname}, false)
	else:
		hud.show_support_feedback("battle.support.recv_" + kind, {"name": pname}, true)


func _build_strip() -> void:
	# The HUD drawer already lists opponents and teams, so there is no banner over the arena.
	coop_strip = null


# The strip sits below the status banner (logical y 10 to 64), with the reward panel under it.
func _layout_coop_ui(field: Rect2) -> void:
	var s := maxf(0.5, minf(size.x / 720.0, size.y / 1280.0)) if size.x > 0.0 else 1.0
	var pad := 16.0 * s
	var w := maxf(100.0, field.size.x - pad * 2.0) if field.size.x > 0.0 else maxf(100.0, size.x - pad * 2.0)
	if reward_panel == null:
		return
	reward_label.add_theme_font_size_override("font_size", maxi(12, int(round(24.0 * s))))
	reward_retry_button.add_theme_font_size_override("font_size", maxi(12, int(round(26.0 * s))))
	reward_retry_button.custom_minimum_size = Vector2(0, 84.0 * s)
	reward_panel.position = Vector2(field.position.x + pad, field.position.y + 114.0 * s)
	reward_panel.size = Vector2(w, 0)
	reward_panel.custom_minimum_size = Vector2(w, 0)


func _refresh_coop_ui() -> void:
	if session == null:
		return
	if reward_panel == null:
		return
	var claims = session.coop_claims
	var st: String = str(claims.state) if claims != null else ""
	reward_panel.visible = st != ""
	reward_retry_button.visible = st == "retry"
	reward_retry_button.text = Loc.t("room.coop.reward.retry_button")
	if st == "":
		return
	var text := ""
	var color := UiStyle.WHITE
	match st:
		"settled":
			# The room session builds this text: egg progress, or the egg received.
			text = str(session.get_coop_reward_text()) if session.has_method("get_coop_reward_text") else Loc.t("room.coop.reward.settled", {"items": reward_items_text(claims.rewards)})
			color = UiStyle.GREEN
		"retry", "settling", "already", "lost", "forfeit", "ineligible", "unavailable", "aborted":
			text = Loc.t("room.coop.reward." + st)
			color = UiStyle.RED if st == "retry" or st == "unavailable" else (UiStyle.GOLD if st == "settling" or st == "already" else UiStyle.MUTED)
		_:
			text = ""
	reward_label.text = text
	reward_label.add_theme_color_override("font_color", color)


# For display only. first_clear appears only in summaries from older sessions.
static func reward_items_text(rewards: Variant) -> String:
	var sm: Dictionary = RemoteSession.CoopClaims.reward_summary(rewards)
	var parts := PackedStringArray()
	if bool(sm.get("first_clear", false)) and Loc.has_key("room.coop.reward.item.first_clear"):
		parts.append(Loc.t("room.coop.reward.item.first_clear"))
	if int(sm.get("marks", 0)) > 0:
		parts.append(Loc.t("room.coop.reward.item.marks", {"count": int(sm.get("marks", 0))}))
	if int(sm.get("eggs", 0)) > 0:
		parts.append(Loc.t("room.coop.reward.item.eggs", {"count": int(sm.get("eggs", 0))}))
	if parts.is_empty():
		parts.append(Loc.t("room.coop.reward.item.saved"))
	return Loc.t("room.coop.list_sep").join(parts)


func _on_reward_retry_pressed() -> void:
	if sfx != null:
		sfx.play_ui("ui_click")
	if session != null and session.has_method("retry_coop_reward"):
		session.retry_coop_reward()


func _on_banner_changed(text: String) -> void:
	if hud != null:
		hud.set_status_banner(text)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
