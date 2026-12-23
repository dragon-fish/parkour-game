class_name DfBindings
extends RefCounted

# dfgk packages/parkour/src/bindings.ts with the browser's PARKOUR_ACTIONS and
# MENU_KEYS (packages/browser/src/key-presets.ts): which physical input each
# bindable action listens to. Pure data and rules; DfKeyboardInputSource reads
# a table through these.
#
# WHAT IS BOUND IS THE SETTINGS PAGE'S (InputBindings, one table for both
# players): SettingsStore.apply_global() hands it to use_settings(), which puts
# it into this form. The defaults here stand only until then. DO NOT read a
# fixed key or button for a bindable action anywhere in this player.
#
# A key is named the way dfgk names it, by its POSITION (KeyboardEvent.code:
# "KeyW", "ShiftLeft"), so a layout change never moves it. code_of() turns a
# Godot key event into that name.
#
# A binding is a Dictionary:
#   {kind = "key", code = "KeyW"}            a key by KeyboardEvent.code
#   {kind = "mouse", button = 0}             a button by MouseEvent.button
#                                            (0 left, 1 middle, 2 right, 3/4 side)
#   {kind = "wheel", direction = "down"}     "up" | "down" | "left" | "right"
# An empty slot is null. A table maps each action id to SLOTS slots.
#
# An action is {id, label, description, defaults: Array, drives: StringName
# (a DfMovementChannels channel), invert: bool}. A binding set is
# {actions: Array, reserved: PackedStringArray}: reserved codes belong to the
# menus and debug tools. DO NOT let a binding take one: the key would then do
# both things at once (R would jump AND respawn).

## Bindings per action: a primary and a secondary.
const SLOTS := 2

static func key(code: String) -> Dictionary:
	return {kind = "key", code = code}

static func mouse(button: int) -> Dictionary:
	return {kind = "mouse", button = button}

static func wheel(direction: String) -> Dictionary:
	return {kind = "wheel", direction = direction}

## Escape, Delete and Backspace are the capture's own controls; Tab and the
## F-keys the debug tools'; R, K, T and the page keys this project's level and
## debug keys; P and N the df panel's pause and single step (DfDebugTools).
static func menu_keys() -> PackedStringArray:
	var keys := PackedStringArray(["Escape", "Delete", "Backspace", "Tab"])
	for i in 12:
		keys.append("F%d" % (i + 1))
	keys.append_array(["KeyR", "KeyK", "KeyT", "KeyP", "KeyN", "PageUp", "PageDown"])
	return keys

## What every parkour body does, dfgk's defaults.
static func parkour_actions() -> Array:
	return [
		{id = "move_forward", drives = DfMovementChannels.FORWARD, label = "前进", description = "向前移动。", defaults = [key("KeyW")]},
		{id = "move_back", drives = DfMovementChannels.BACK, label = "后退", description = "向后移动。", defaults = [key("KeyS")]},
		{id = "move_left", drives = DfMovementChannels.LEFT, label = "向左", description = "向左平移。", defaults = [key("KeyA")]},
		{id = "move_right", drives = DfMovementChannels.RIGHT, label = "向右", description = "向右平移。", defaults = [key("KeyD")]},
		{id = "jump", drives = DfMovementChannels.UP, label = "跳跃", description = "跳跃，以及一切向上的动作。可以绑定到滚轮：每滚动一格算按下一次。", defaults = [key("Space")]},
		{id = "crouch", drives = DfMovementChannels.DOWN, label = "蹲下", description = "蹲下、滑铲，以及一切向下的动作。", defaults = [key("ShiftLeft")]},
		# Walk is held on Ctrl. C walks as well: in a browser Ctrl+W closes the
		# tab, and dfgk's table is the one this player plays to. DO NOT drop C
		# from the defaults.
		{id = "walk", drives = DfMovementChannels.WALK, label = "慢走", description = "按住时放慢移动速度。", defaults = [key("ControlLeft"), key("KeyC")]},
		{id = "turn", drives = DfMovementChannels.TURN, label = "转身", description = "快速转身 180 度。", defaults = [key("KeyQ")]},
	]

## What is bound on top of the parkour body's: the attack and the view switch,
## read by PlayerDf as presses, and the chase view's framing (DfChaseFraming). They drive no
## movement channel.
static func sandbox_actions() -> Array:
	return [
		{id = "melee", label = "攻击", description = "踢开面前的玻璃。", defaults = [mouse(0)]},
		{id = "toggle_view", label = "切换视角", description = "在第一人称与第三人称之间切换。", defaults = [key("KeyV")]},
		{id = "zoom_in", label = "镜头拉近", description = "第三人称下拉近镜头。", defaults = [wheel("up")]},
		{id = "zoom_out", label = "镜头拉远", description = "第三人称下拉远镜头。", defaults = [wheel("down")]},
		{id = "frame_camera", label = "调整镜头", description = "第三人称下按住并移动鼠标调整镜头构图，单击切换左右肩。", defaults = [mouse(1)]},
	]

static func parkour_set() -> Dictionary:
	return {actions = parkour_actions() + sandbox_actions(), reserved = menu_keys()}

## The table in use. Empty until first asked for, then the defaults until use()
## puts another in.
static var _current: Dictionary = {}

static func current() -> Dictionary:
	if _current.is_empty():
		_current = default_bindings(parkour_set())
	return _current

static func use(table: Variant) -> void:
	_current = sanitize_bindings(parkour_set(), table)

## Puts the settings page's table (InputBindings) into use.
##
## The settings page does not tell a left Shift from a right one, so such a key
## becomes both, and an action here can hold more than SLOTS bindings.
static func use_settings(table: Dictionary) -> void:
	var out := {}
	for id: String in default_bindings(parkour_set()):
		var slots: Array = []
		for binding: Dictionary in table.get(id, []):
			slots.append_array(_from_settings(binding))
		out[id] = slots
	_current = out

static func _from_settings(binding: Dictionary) -> Array:
	if not InputBindings.is_valid(binding):
		return []
	if binding.kind == InputBindings.KIND_KEY:
		var left := code_for(int(binding.code), KEY_LOCATION_LEFT)
		var right := code_for(int(binding.code), KEY_LOCATION_RIGHT)
		return [key(left)] if left == right else [key(left), key(right)]
	var direction := wheel_of(int(binding.button))
	return [wheel(direction)] if direction != "" else [mouse(mouse_button_of(int(binding.button)))]

static func valid_binding(binding: Variant) -> bool:
	if not (binding is Dictionary):
		return false
	var b: Dictionary = binding
	match b.get("kind"):
		"key":
			return b.get("code") is String and b.code != ""
		"mouse":
			return (b.get("button") is int) and int(b.button) >= 0
		"wheel":
			return b.get("direction") in ["up", "down", "left", "right"]
	return false

static func same_binding(a: Variant, b: Variant) -> bool:
	if not (a is Dictionary) or not (b is Dictionary) or a.get("kind") != b.get("kind"):
		return false
	match a.kind:
		"key":
			return a.get("code") == b.get("code")
		"mouse":
			return a.get("button") == b.get("button")
	return a.get("direction") == b.get("direction")

## Every action at its shipped default.
static func default_bindings(binding_set: Dictionary) -> Dictionary:
	var table := {}
	for action: Dictionary in binding_set.actions:
		var slots: Array = []
		for binding: Dictionary in action.defaults.slice(0, SLOTS):
			slots.append(binding.duplicate())
		while slots.size() < SLOTS:
			slots.append(null)
		table[action.id] = slots
	return table

## A stored table made safe to use: every action present with exactly SLOTS
## slots, anything malformed or reserved emptied. An action the table lacks
## (added since it was saved) takes its default; an action saved with both
## slots empty stays unbound: the player cleared it.
static func sanitize_bindings(binding_set: Dictionary, raw: Variant) -> Dictionary:
	var table := default_bindings(binding_set)
	if not (raw is Dictionary):
		return table
	for id: String in table.keys():
		var saved: Variant = (raw as Dictionary).get(id)
		if not (saved is Array):
			continue
		var slots: Array = []
		for binding: Variant in (saved as Array).slice(0, SLOTS):
			slots.append((binding as Dictionary).duplicate() if valid_binding(binding) and not is_reserved(binding_set, binding) else null)
		while slots.size() < SLOTS:
			slots.append(null)
		table[id] = slots
	return table

static func is_reserved(binding_set: Dictionary, binding: Dictionary) -> bool:
	return binding.get("kind") == "key" and binding_set.reserved.has(binding.get("code"))

## The action `binding` is bound to in `table`, or "".
static func owner_of(table: Dictionary, binding: Dictionary) -> String:
	for id: String in table:
		for slot: Variant in table[id]:
			if same_binding(slot, binding):
				return id
	return ""

## Whether `binding` is one of `action`'s.
static func bound_to(table: Dictionary, action: String, binding: Dictionary) -> bool:
	for slot: Variant in table.get(action, []):
		if same_binding(slot, binding):
			return true
	return false

## Puts `binding` in `action`'s `slot`. Taken by another action, it is swapped:
## that action gets what the slot held. The table is changed in place.
static func bind(table: Dictionary, action: String, slot: int, binding: Variant) -> void:
	assert(table.has(action), "No action \"%s\"" % action)
	var slots: Array = table[action]
	var previous: Variant = slots[slot] if slot < slots.size() else null
	if binding != null:
		for other: Array in table.values():
			for i in other.size():
				if same_binding(other[i], binding):
					other[i] = previous
					break
	slots[slot] = binding

const _MOUSE_NAMES := {0: "鼠标左键", 1: "鼠标中键", 2: "鼠标右键", 3: "鼠标侧键 1", 4: "鼠标侧键 2"}
const _WHEEL_NAMES := {up = "滚轮上", down = "滚轮下", left = "滚轮左", right = "滚轮右"}
const _KEY_NAMES := {
	Space = "空格", ShiftLeft = "左 Shift", ShiftRight = "右 Shift", ControlLeft = "左 Ctrl", ControlRight = "右 Ctrl",
	AltLeft = "左 Alt", AltRight = "右 Alt", MetaLeft = "左 Win", MetaRight = "右 Win", Enter = "回车", CapsLock = "大写锁定",
	ArrowUp = "↑", ArrowDown = "↓", ArrowLeft = "←", ArrowRight = "→", Backquote = "`", Minus = "-", Equal = "=",
	BracketLeft = "[", BracketRight = "]", Backslash = "\\", Semicolon = ";", Quote = "'", Comma = ",", Period = ".", Slash = "/",
}

## What a binding is called on screen.
static func binding_label(binding: Dictionary) -> String:
	if binding.kind == "mouse":
		return _MOUSE_NAMES.get(int(binding.button), "鼠标按键 %d" % int(binding.button))
	if binding.kind == "wheel":
		return _WHEEL_NAMES[binding.direction]
	var code: String = binding.code
	if _KEY_NAMES.has(code):
		return _KEY_NAMES[code]
	if code.begins_with("Key"):
		return code.substr(3)
	if code.begins_with("Digit"):
		return code.substr(5)
	if code.begins_with("Numpad"):
		return "小键盘 " + code.substr(6)
	return code

## The key to show in a prompt for `action`: its first bound slot.
## DELIBERATELY UGLY for an action that does not exist ("???"), so a wrong id
## shows on screen in the first playtest.
static func action_key_label(table: Dictionary, action: String) -> String:
	if not table.has(action):
		return "???"
	for slot: Variant in table[action]:
		if slot != null:
			return binding_label(slot)
	return "未绑定"

# --- Godot events in dfgk's names ---------------------------------------------

const _NAMED_KEYS := {
	KEY_SPACE: "Space", KEY_ENTER: "Enter", KEY_KP_ENTER: "NumpadEnter", KEY_TAB: "Tab",
	KEY_ESCAPE: "Escape", KEY_BACKSPACE: "Backspace", KEY_DELETE: "Delete", KEY_INSERT: "Insert",
	KEY_HOME: "Home", KEY_END: "End", KEY_PAGEUP: "PageUp", KEY_PAGEDOWN: "PageDown",
	KEY_UP: "ArrowUp", KEY_DOWN: "ArrowDown", KEY_LEFT: "ArrowLeft", KEY_RIGHT: "ArrowRight",
	KEY_CAPSLOCK: "CapsLock", KEY_QUOTELEFT: "Backquote", KEY_MINUS: "Minus", KEY_EQUAL: "Equal",
	KEY_BRACKETLEFT: "BracketLeft", KEY_BRACKETRIGHT: "BracketRight", KEY_BACKSLASH: "Backslash",
	KEY_SEMICOLON: "Semicolon", KEY_APOSTROPHE: "Quote", KEY_COMMA: "Comma", KEY_PERIOD: "Period",
	KEY_SLASH: "Slash",
}

## The binding a key or button event is made of, pressed or released, or null.
static func from_event(event: InputEvent) -> Variant:
	if event is InputEventKey:
		var code := code_of(event)
		return key(code) if code != "" else null
	if event is InputEventMouseButton:
		var index := (event as InputEventMouseButton).button_index
		var direction := wheel_of(index)
		if direction != "":
			return wheel(direction)
		var button := mouse_button_of(index)
		return mouse(button) if button >= 0 else null
	return null

## Whether `event` is one of `action`'s bindings in the table in use.
static func matches(event: InputEvent, action: String) -> bool:
	var binding: Variant = from_event(event)
	return binding != null and bound_to(current(), action, binding)

## The KeyboardEvent.code a key event's physical key has, or "" when it has none.
static func code_of(event: InputEventKey) -> String:
	return code_for(event.physical_keycode, event.location)

## A key this table has no dfgk name for is called by its number: the settings
## page can bind any key, and each must reach the player.
static func code_for(k: int, location: int) -> String:
	if k >= KEY_A and k <= KEY_Z:
		return "Key" + char(k)
	if k >= KEY_0 and k <= KEY_9:
		return "Digit" + char(k)
	if k >= KEY_F1 and k <= KEY_F12:
		return "F%d" % (k - KEY_F1 + 1)
	if k >= KEY_KP_0 and k <= KEY_KP_9:
		return "Numpad%d" % (k - KEY_KP_0)
	var side := "Right" if location == KEY_LOCATION_RIGHT else "Left"
	match k:
		KEY_SHIFT:
			return "Shift" + side
		KEY_CTRL:
			return "Control" + side
		KEY_ALT:
			return "Alt" + side
		KEY_META:
			return "Meta" + side
	return _NAMED_KEYS.get(k, "" if k == KEY_NONE else "Physical%d" % k)

## A Godot mouse button in MouseEvent.button numbering, or -1 for a wheel.
static func mouse_button_of(index: int) -> int:
	match index:
		MOUSE_BUTTON_LEFT:
			return 0
		MOUSE_BUTTON_MIDDLE:
			return 1
		MOUSE_BUTTON_RIGHT:
			return 2
		MOUSE_BUTTON_XBUTTON1:
			return 3
		MOUSE_BUTTON_XBUTTON2:
			return 4
		MOUSE_BUTTON_NONE, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT:
			return -1
	return index - 1

## The wheel direction a Godot mouse button is, or "".
static func wheel_of(index: int) -> String:
	match index:
		MOUSE_BUTTON_WHEEL_UP:
			return "up"
		MOUSE_BUTTON_WHEEL_DOWN:
			return "down"
		MOUSE_BUTTON_WHEEL_LEFT:
			return "left"
		MOUSE_BUTTON_WHEEL_RIGHT:
			return "right"
	return ""
