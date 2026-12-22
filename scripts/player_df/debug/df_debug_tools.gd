class_name DfDebugTools
extends Node

# dfgk browser/debug-tools.ts and shortcuts.ts debugKeys, for the df player:
# the F1 panel (DfDebugPanel) and the debugging aids around it -- the overlays
# (F3 collision, F4 paths, F6 body, F7 probes, F8 history, F9 doll), slow
# motion, pause (P) and single steps (N). Noclip (T) stays the player's key.
# The HUD is PKG's DebugHud (Tab), whose tier the panel's status choice sets.
# With F3 on, a death ragdoll's capsules and joint limits are drawn as well
# (DfRagdollDebug), as dfgk's scene debug draws the corpse.
#
# PAUSE STOPS THE LEVEL, not the tree: the level's root goes
# PROCESS_MODE_DISABLED, as dfgk's loop stops ticking everything. DO NOT use
# SceneTree.paused for it: that is the pause menu's, which unpauses on Esc and
# would take the debug pause with it. This node and the panel run ALWAYS.
#
# THE TIME SCALE KEEPS dfgk's FIXED 1/60 s TICK: the engine's time scale and its
# tick rate move together (as tools/animation_lab.gd's recording clock does),
# so a slowed run is fewer ticks a second, each as long as ever. Scaling the time
# alone would make every tick shorter, a different integration.

const TIME_SCALES := ["1", "0.25", "0.05"]
const MODES := ["off", "brief", "full"]
## dfgk's OVERLAYS: key, state name, label.
const OVERLAYS := [
	[KEY_F3, "collision", "F3  隐藏碰撞 / 区域 / 兴趣线"],
	[KEY_F4, "paths", "F4  轨迹与预测"],
	[KEY_F6, "body", "F6  角色框与速度"],
	[KEY_F7, "probes", "F7  动作探针"],
	[KEY_F8, "history", "F8  事件与速度曲线"],
	[KEY_F9, "doll", "F9  第一人称姿势小人"],
]
## Feet positions kept for the F4 trail: ten seconds (dfgk HISTORY).
const TRAIL := 600

var player: PlayerDf
var dials := DfDials.new()
var panel: DfDebugPanel
## Which overlays are on (dfgk DebugTools.state), F3 and F9 read through their
## owners.
var state := {paths = false, body = false, probes = false, history = false}
var time_scale := "1"

var _draw: DfCharacterDebug
var _ragdoll_draw: DfDebugDraw
var _history: DfHistoryView
var replay := DfReplayLog.new()
var _notice: Label
var _triggers: TriggerDebug
var _layer: CanvasLayer
var _level: Node = null
var _paused := false
var _step_pending := false
var _base_ticks := 60

func _init(p_player: PlayerDf) -> void:
	player = p_player
	name = "DfDebugTools"
	process_mode = Node.PROCESS_MODE_ALWAYS
	# First of every physics step, last of every frame: see _physics_process().
	process_physics_priority = -1000
	process_priority = 1000

func _ready() -> void:
	_base_ticks = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	_draw = DfCharacterDebug.new()
	_draw.player = player
	add_child(_draw)
	_ragdoll_draw = DfDebugDraw.new()
	add_child(_ragdoll_draw)
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	_history = DfHistoryView.new()
	_history.player = player
	_history.visible = false
	_layer.add_child(_history)
	_notice = Label.new()
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_notice.offset_top = 40.0
	_notice.add_theme_constant_override("outline_size", 6)
	_notice.add_theme_color_override("font_outline_color", Color.BLACK)
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.modulate.a = 0.0
	_layer.add_child(_notice)
	_triggers = TriggerDebug.new()
	_triggers.name = "TriggerDebug"
	add_child(_triggers)
	panel = DfDebugPanel.new(dials)
	panel.opened.connect(_on_panel_opened)
	add_child(panel)

func _exit_tree() -> void:
	_set_time_scale("1")
	if _paused:
		set_paused(false)

## The debug tools' own switches, choices and the step (dfgk debugTools apply()).
## `dev` keeps a development build's overlays apart from a release build's.
func register() -> void:
	var dev := "dev." if OS.is_debug_build() else "prod."
	dials.add_switch("布娃娃第一人称", func() -> bool: return player.view.ragdoll_eye,
		func(on: bool) -> void: player.view.ragdoll_eye = on, dev + "ragdollEye")
	for overlay: Array in OVERLAYS:
		var key: String = overlay[1]
		dials.add_switch(overlay[2], overlay_shown.bind(key), show_overlay.bind(key), dev + key)
	dials.add_switch("noclip (T)", func() -> bool: return player.noclip,
		func(on: bool) -> void:
			if on != player.noclip:
				player.toggle_noclip())
	dials.add_switch("paused (P)", func() -> bool: return _paused, set_paused)
	dials.add_choice("F2  状态 (Tab)", PackedStringArray(MODES), hud_mode, set_hud_mode, dev + "mode")
	dials.add_choice("time scale", PackedStringArray(TIME_SCALES), func() -> String: return time_scale, _set_time_scale)
	dials.add_action("step one frame (N)", step_once)
	dials.add_action("F5  保存最近 10 秒", save_replay)

# --- overlays ------------------------------------------------------------------

func overlay_shown(key: String) -> bool:
	match key:
		"collision":
			return _triggers != null and _triggers.overlay_shown()
		"doll":
			return player.view.show_doll
	return bool(state[key])

func show_overlay(on: bool, key: String) -> void:
	match key:
		"collision":
			_triggers.set_shown(on)
		"doll":
			player.view.show_doll = on
		_:
			state[key] = on
	if key == "paths" and not on:
		_draw.trail.clear()
	if key == "history":
		_history.visible = on
		if not on:
			_history.history.clear()

## The overlay lines drawn by the last frame, for a headless check.
var lines_drawn: int:
	get:
		return _draw.drawn

## PKG's HUD tier, in dfgk's words.
func hud_mode() -> String:
	var hud := _hud()
	return MODES[hud.current_tier()] if hud != null else "off"

func set_hud_mode(mode: String) -> void:
	var hud := _hud()
	if hud != null:
		hud.set_tier(MODES.find(mode))

func _hud() -> DebugHud:
	var level := _level_root()
	if level == null:
		return null
	for node in level.find_children("*", "CanvasLayer", true, false):
		if node is DebugHud:
			return node
	return null

## The last ten seconds of play to a file, whose path goes to the clipboard.
func save_replay() -> void:
	var path := replay.save(_level_root().scene_file_path)
	if path != "":
		path = ProjectSettings.globalize_path(path)
		DisplayServer.clipboard_set(path)
	_notice.text = "已保存最近 10 秒，路径已复制\n%s" % path if path != "" else "保存失败：没有可保存的记录，或无法写入文件"
	_notice.modulate.a = 1.0
	var fade := _notice.create_tween()
	fade.tween_interval(3.0)
	fade.tween_property(_notice, "modulate:a", 0.0, 0.5)

# --- the clock -----------------------------------------------------------------

func set_paused(on: bool) -> void:
	_paused = on
	_step_pending = false
	var level := _level_root()
	if level != null:
		level.process_mode = Node.PROCESS_MODE_DISABLED if on else Node.PROCESS_MODE_INHERIT
	if not on:
		# Keys let go of while the level took no input.
		player.reset_input()

var paused: bool:
	get:
		return _paused

## dfgk loop.stepOnce(): paused, and one tick more.
func step_once() -> void:
	if not _paused:
		set_paused(true)
	_step_pending = true

func _set_time_scale(scale: String) -> void:
	time_scale = scale
	var factor := float(scale)
	Engine.physics_ticks_per_second = maxi(1, roundi(_base_ticks * factor))
	Engine.time_scale = factor

## Runs FIRST in every physics step: a step asked for lets the level run this one
## tick; _process() stops it again once the frame is drawn.
func _physics_process(_delta: float) -> void:
	if _paused:
		var level := _level_root()
		if level != null:
			level.process_mode = Node.PROCESS_MODE_INHERIT if _step_pending else Node.PROCESS_MODE_DISABLED
		_step_pending = false
		return
	if player.character == null:
		return
	if player.rules.dead:
		return
	replay.record(player.character, player.figure)
	if state.paths:
		_draw.trail.append(player.character.footing)
		if _draw.trail.size() > TRAIL:
			_draw.trail.pop_front()
	if state.history:
		_history.record()

## Runs LAST in every frame.
func _process(_delta: float) -> void:
	if _paused:
		var level := _level_root()
		if level != null:
			level.process_mode = Node.PROCESS_MODE_DISABLED
	_draw.render(Engine.get_physics_interpolation_fraction(), state)
	var doll: DfRagdoll = player.death_ragdoll.corpse if player.death_ragdoll != null else null
	var collision := overlay_shown("collision")
	if collision and doll != null:
		DfRagdollDebug.draw_doll(_ragdoll_draw, doll)
	_ragdoll_draw.flush(collision and doll != null)
	if state.history:
		_history.refresh()

## The level: the topmost node above the player under the tree's root.
func _level_root() -> Node:
	if _level != null and is_instance_valid(_level):
		return _level
	var n: Node = player
	while n.get_parent() != null and n.get_parent() != get_tree().root:
		n = n.get_parent()
	_level = n if n != player else player
	return _level

# --- keys ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo or key.alt_pressed or key.meta_pressed or key.ctrl_pressed:
		return
	if get_tree().paused:
		return
	match key.physical_keycode:
		KEY_P:
			set_paused(not _paused)
		KEY_N:
			step_once()
		KEY_F5:
			save_replay()
		_:
			var found := false
			for overlay: Array in OVERLAYS:
				# F3 is TriggerDebug's own key.
				if overlay[0] == key.physical_keycode and overlay[1] != "collision":
					show_overlay(not overlay_shown(overlay[1]), overlay[1])
					found = true
			if not found:
				return
	get_viewport().set_input_as_handled()
	dials.sync()

func _on_panel_opened() -> void:
	dials.sync()
