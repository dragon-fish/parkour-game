class_name DfPanelDials
extends RefCounted

# What dfgk's sandbox puts in its F1 panel, for the df player, in the order its
# plugins register it: the player's switches, choices, actions and pages
# (engine/player/player.ts), a switch per move and per mod (engine/mods.ts),
# the first-person motion's page (engine/player/first-person-motion.ts), then
# the debug tools' (DfDebugTools.register()) and the pause menu's action.
#
# Each control is bound to the live value it controls, never to a copy. Left
# out, for want of the thing they switch in this port: the mec and swim mods,
# and the body choice (the figure is never drawn without the worn body).

## dfgk body/hand-grip.ts HANDS.
const HANDS := preload("res://scripts/player_df/ik/df_hands.gd")

static func register(player: PlayerDf, tools: DfDebugTools, move_names: Array) -> void:
	var dials := tools.dials
	_player(player, dials)
	_mods(player, dials, move_names)
	_first_person_motion(player, dials)
	tools.register()
	dials.add_action("main menu", func() -> void: PauseUi.go_to_main_menu())

static func _player(player: PlayerDf, dials: DfDials) -> void:
	var view := player.view
	var character := player.character
	var c := player.config
	# [PKG] The rarer switches live in the F1 panel; only what is reached for in
	# the middle of a move keeps a key. The chosen view is kept with the chase
	# framing (DfChaseFraming), not here.
	dials.add_switch("third person", func() -> bool: return view.chase,
		func(on: bool) -> void:
			view.chase = on
			view.framing.on = on
			view.framing.save(), "", DfChaseFraming.new().on)
	dials.add_switch("stride warping", func() -> bool: return _ik_switch(player, "stride_warp"),
		func(on: bool) -> void: _set_ik_switch(player, "stride_warp", on), "stride warping")
	dials.add_switch("foot placement", func() -> bool: return _ik_switch(player, "foot_placement"),
		func(on: bool) -> void: _set_ik_switch(player, "foot_placement", on), "foot placement")
	dials.add_switch("hand grip", func() -> bool: return _ik_switch(player, "hand_grip"),
		func(on: bool) -> void: _set_ik_switch(player, "hand_grip", on), "hand grip")
	dials.add_switch("受击镜头晃动", func() -> bool: return view.damage_shake,
		func(on: bool) -> void:
			view.damage_shake = on
			if not on:
				view.damage.reset(), "受击镜头晃动")
	dials.add_switch("窄边站不住", func() -> bool: return c.body.slide_off_ledges,
		func(on: bool) -> void: c.body.slide_off_ledges = on, "窄边站不住")
	# Read once, when a death begins.
	dials.add_switch("死亡布娃娃", func() -> bool: return player.ragdoll_death,
		func(on: bool) -> void: player.ragdoll_death = on, "死亡布娃娃")
	dials.add_choice("body shape", PackedStringArray(["cylinder", "box"]), func() -> String: return c.body.shape,
		func(shape: String) -> void:
			c.body.shape = shape
			character.apply_body_config(), "body shape")
	var vault: DfSpeedVaultMoveConfig = c.move(DfSpeedVaultMoveConfig)
	dials.add_choice("vault table", PackedStringArray(["PKG", "ME"]), func() -> String: return vault.table,
		vault.use_table, "vault table")
	dials.add_action("respawn", func() -> void: _arena_call(player, "respawn_at_checkpoint"))
	dials.add_action("restart", func() -> void: _arena_call(player, "restart_from_spawn"))

	dials.add_group("stride", DfDials.static_fields(DfStrideWarp, ["MIN", "MAX", "PELVIS_DROP", "CADENCE", "EASE_TIME"]))
	dials.add_group("feet", DfDials.static_fields(DfFootPlacement, ["REACH", "PELVIS_DROP", "FIRM_BELOW", "AT_RUN",
		"EASE_TIME", "SMOOTH_STEPS", "SEARCH_RADIUS", "SEARCH_BUDGET", "LEVEL_GAP", "LEVEL_RADIUS", "LEVEL_BUDGET"]))
	dials.add_group("swing legs", DfDials.static_fields(DfSwingLegs, ["FRONT", "BACK", "HIGHEST", "PUSH_FROM",
		"PUSH_FULL", "LINGER", "TURNOVER", "STRENGTH", "HOLD", "WEIGHT", "FRONT_STRAIGHT", "BACK_STRAIGHT", "CURL", "SPLIT"]))
	dials.add_group("hands", DfDials.static_fields(HANDS, ["WRIST_BELOW", "WRIST_OUT", "WIDEN", "SHIMMY_REACH",
		"STEP_AT", "SHUFFLE_STEP", "SHUFFLE_TIME", "SHUFFLE_LIFT", "SHUFFLE_DONE", "TRAIL_UNTIL", "STEP_LIFT",
		"EASE_TIME", "CORNER_LIFT", "CORNER_REACH", "FINGER_TIP", "TURN", "TURN_ANGLE", "TURN_RETURN",
		"TURN_SWING", "TURN_TIME", "HANG_REACH", "HANG_OUT", "HANG_BACK", "VAULT_PLANT_FROM", "VAULT_PLANT_UNTIL",
		"CLIMB_PLANT_FROM", "CLIMB_PLANT_UNTIL", "PLANT_EASE", "PLANT_IN", "PLANT_ABOVE", "PLANT_LEAN",
		"PLANT_STRAIGHT", "PLANT_SPLAY", "CLIMB_LET_GO", "PROP_OUT", "PROP_AHEAD", "PROP_FROM", "PROP_SPLAY"]))
	# dfgk CHASE minus its probe radius; `back` is the framing's own, saved with it.
	var chase := DfDials.static_fields(DfChaseFraming, ["RIGHT", "UP"])
	chase.append({label = "back", target = view.framing, property = "back", default = DfChaseFraming.new().back})
	chase.append_array(DfDials.static_fields(DfChaseFraming, ["MIN_FRACTION", "SHOULDER_TIME"]))
	dials.add_group("chase", chase, view.framing.save)
	dials.add_group("nod", DfDials.static_fields(DfViewNod, ["THIRD_PERSON_SCALE", "JUMP_MIN_DEG", "JUMP_DEG",
		"JUMP_SPEED_REF", "JUMP_RISE", "JUMP_RECOVER", "LAND_DEG", "LAND_RISE", "LAND_RECOVER", "COIL_LAND_DEG",
		"COIL_LAND_RISE", "COIL_LAND_RECOVER", "COIL_LAND_BOUNCE_DEG", "HARD_LANDING_DEG", "TURN_ROLL_MAX_DEG",
		"TURN_ROLL_RATE_REF", "TURN_ROLL_SPEED_REF", "TURN_ROLL_SMOOTH", "WALL_ROLL_DEG", "WALL_ROLL_SPEED",
		"VAULT_ROLL_DEG", "VAULT_ROLL_EASE", "SWING_PITCH_DEG", "SWING_LEVEL_TIME"]))
	dials.add_group("蹲下起立", DfDials.static_fields(DfFigure, ["CROUCH_RATE"]))
	dials.add_group("跨步跳", DfDials.static_fields(DfLeap, ["FRONT_THIGH_DEG", "FRONT_KNEE_DEG", "BACK_THIGH_DEG", "FRONT_ARM_DEG",
		"BACK_ARM_DEG", "PASS_TIME", "OPEN_TIME", "BOARD_PUSH", "KEPT", "REACH_LATE", "GATHERED_BY", "HIPS_TURN_DEG", "CHEST_SHARE", "EYE_ARM_LESS_DEG", "EYE_LIFT_LESS", "EDGE_OUT", "EDGE_OUT_WIDE", "EDGE_OUT_TIME", "EDGE_LIFT", "FROM_SPEED"]))
	dials.add_group("侧跳甩手", DfDials.static_fields(DfDodgeArms, ["RATE", "LIFT", "LIFT_HELD", "LIFT_GONE", "LIFT_BACK", "COME", "GO"]))
	dials.add_group("横移歪头", DfDials.static_fields(DfViewNod, ["STRAFE_ROLL_DEG", "STRAFE_ROLL_SPEED_REF", "STRAFE_ROLL_SMOOTH"]))
	dials.add_group("侧跳歪头", DfDials.static_fields(DfViewNod, ["DODGE_ROLL_DEG", "DODGE_ROLL_RISE", "DODGE_ROLL_RECOVER"]))
	dials.add_group("伸手够杆", DfDials.static_fields(DfReachAhead, ["AHEAD", "LET_GO", "STAGGER", "STAGGER_OFF_BAR", "THROW", "BEND", "BACK_OFF_BAR_DEG", "OUT_OFF_BAR_DEG", "BACK_TRAVEL", "BACK_SHARE", "BEND_OFF_BAR", "HIGH_OFF_BAR_DEG", "HIGH_EYE_DEG", "BEND_EYE", "LET_GO_OFF_BAR", "LET_GO_LANDED", "WIDE_DEG", "WIDE_END_DEG", "EXTENT"]))
	dials.add_group("跑步摆手", DfDials.static_fields(DfRunArms, ["UP", "AHEAD", "OUT", "GONE_DOWN_DEG", "MORE_UP", "MORE_UP_DEG", "FROM_SPEED", "FULL_SPEED", "EASE"]))
	var line: DfLineMoveConfig = c.move(DfLineMoveConfig)
	var beam := DfDials.static_fields(DfBeamView, ["ROLL_DEG", "ROLL_OUTSIDE", "ROLL_EARLY", "ROLL_EASE", "STEP_DEG",
		"FEAR_DARK", "FEAR_WIDTH", "FEAR_DIM", "FEAR_EASE",
		"BREATH_FROM", "BREATH_TIME", "BREATH_DEPTH"])
	beam.append_array(DfDials.fields_of(line).filter(func(f: Dictionary) -> bool: return String(f.property).begins_with("balance_")))
	dials.add_group("平衡木", beam)
	dials.add_group("平衡木姿势", DfDials.static_fields(DfBeamPose, ["LEGS_DEG", "WAIST_DEG", "LOW_ARM_DEG", "LOW_FOREARM_DEG",
		"HIGH_FOREARM_DEG", "EARLY", "EYE_UPPER_DEG", "EYE_FOREARM_DEG", "ARMS_UP", "ARMS_DOWN", "HEAD_LEVEL", "FLAP_DEG", "FLAP_MORE_DEG", "FLAP_UPPER", "FLAP_RATE", "LEGS_EASE",
		"WAIST_EASE", "ARM_RATE", "ARM_DAMPING", "FOREARM_RATE", "FOREARM_DAMPING", "FOREARM_WHIP"]))
	dials.add_group("eye", DfDials.fields_of(view.first_person_eye, PackedStringArray(["gait_scale"])))
	if player.figure != null:
		dials.add_group("beriul", DfDials.static_fields(DfWornBody, ["THIRD_PERSON_SCALE", "HANG_DOWN", "HANG_OUT",
			"HANG_FORWARD", "STRIDE"]))
	dials.add_group("body", DfDials.fields_of(c.body, PackedStringArray(["shape"])), character.apply_body_config)
	for name in ["speed", "air", "jump", "intent", "landing", "view", "probe"]:
		dials.add_group(name, DfDials.fields_of(c.get(name)))
	for move: DfMoveConfig in c.move_config_list():
		var title := (move.get_script() as GDScript).get_global_name()
		dials.add_group(title.trim_prefix("Df").trim_suffix("MoveConfig"), DfDials.fields_of(move))

## A switch per move but Walking and Falling, and per mod this port has.
static func _mods(player: PlayerDf, dials: DfDials, move_names: Array) -> void:
	var moves := player.character.moves
	for name: StringName in move_names:
		if name == MoveNames.WALKING or name == MoveNames.FALLING:
			continue
		var owner := "panel:" + name
		var state := {on = true}
		dials.add_switch("move: " + name, func() -> bool: return state.on,
			func(on: bool) -> void:
				state.on = on
				if on:
					moves.enable(name, owner)
				else:
					moves.disable(name, owner))
	dials.add_switch("mod: lines", func() -> bool: return player.lines_installed, player.set_lines_installed)

static func _first_person_motion(player: PlayerDf, dials: DfDials) -> void:
	dials.add_group("第一人称镜头", DfDials.fields_of(player.view.motion))

static func _ik_switch(player: PlayerDf, switch: String) -> bool:
	return player.figure == null or bool(player.figure.ik.get(switch))

static func _set_ik_switch(player: PlayerDf, switch: String, on: bool) -> void:
	if player.figure != null:
		player.figure.ik.set(switch, on)

## Calls `method` on the Arena the player is in, if it is in one.
static func _arena_call(player: PlayerDf, method: String) -> void:
	var n: Node = player.get_parent()
	while n != null and not n.has_method(method):
		n = n.get_parent()
	if n != null:
		n.call(method)
