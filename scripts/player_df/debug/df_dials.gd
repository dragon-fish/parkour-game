class_name DfDials
extends RefCounted

# dfgk engine/services/dials.ts: what the df F1 panel (DfDebugPanel) shows --
# switches, choices, actions, and pages of numeric dials read off the objects
# they tune. Registered in order and laid out in that order.
#
# A KEPT control (persist) is restored as it is registered and saved whenever
# it changes, in its own file under user://. DO NOT keep one that does more
# than show or tune (noclip, pause, the time scale): restored at load it
# strands the player.
#
# Nothing is read or written until `keep` is set, and only PlayerDf sets it,
# outside a headless run: a test, and the parity harness, start from dfgk's
# defaults whatever was saved by play (the collider shape and the vault table
# change the simulation), and a headless run never overwrites what play saved.

## Injectable, as DfChaseFraming.prefs_path is: a test points it at its own file.
static var prefs_path := "user://df_panel_prefs.cfg"
const SECTION := "dials"

## Each {label, get: Callable, set: Callable, persist: String, default}; persist
## "" is not kept.
var switches: Array[Dictionary] = []
## Each {label, options: PackedStringArray, get, set, persist, default}.
var choices: Array[Dictionary] = []
## Each {label, run: Callable}.
var actions: Array[Dictionary] = []
## Each {title, fields: Array of {label, target: Object, property: String, default},
## changed: Callable}. A field's target is an object or, for a static var, its
## script.
var groups: Array[Dictionary] = []
## Whether kept controls are restored and saved at all.
var keep := false
## After a control or a page was added: the panel lays itself out again.
var on_registered: Callable = Callable()
## After values changed from outside the panel: the panel shows them again.
var on_synced: Callable = Callable()

## Static dials' values before anything tuned them, by script and name: they
## outlive the player, so a later one's panel would find them already changed.
static var _static_defaults := {}

var _saved := ConfigFile.new()
var _loaded := false

## `persist`: "" not kept, else the key it is kept under (dfgk keys a kept
## control by its label unless given one). `default`: what counts as unchanged, for
## a control something else restores before this; else its value now.
func add_switch(label: String, getter: Callable, setter: Callable, persist: String = "", default: Variant = null) -> void:
	var control := {label = label, get = getter, set = setter, persist = persist,
		default = getter.call() if default == null else default}
	_restore(control)
	switches.append(control)
	_registered()

func add_choice(label: String, options: PackedStringArray, getter: Callable, setter: Callable,
		persist: String = "") -> void:
	var control := {label = label, options = options, get = getter, set = setter, persist = persist, default = getter.call()}
	_restore(control)
	choices.append(control)
	_registered()

func add_action(label: String, run: Callable) -> void:
	actions.append({label = label, run = run})
	_registered()

## A page of dials. `fields` from fields_of() and static_fields().
func add_group(title: String, fields: Array, changed: Callable = Callable()) -> void:
	groups.append({title = title, fields = fields, changed = changed})
	_registered()

## Whether a control is off its default.
static func control_changed(control: Dictionary) -> bool:
	return (control.get as Callable).call() != control.default

## Whether a page's field is off its default.
static func field_changed(field: Dictionary) -> bool:
	var value: Variant = (field.target as Object).get(field.property)
	return value != field.default if value is bool else absf(float(value) - float(field.default)) > 1e-4

## Sets a control from the panel, and keeps the value if the control is kept.
func change(control: Dictionary, value: Variant) -> void:
	(control.set as Callable).call(value)
	if control.persist != "":
		_store(control.persist, value)
		_save()

## After a change made from outside the panel (a key): saves the kept controls
## and redraws the panel.
func sync() -> void:
	var dirty := false
	for control: Dictionary in switches + choices:
		if control.persist != "":
			_store(control.persist, (control.get as Callable).call())
			dirty = true
	if dirty:
		_save()
	if on_synced.is_valid():
		on_synced.call()

## dfgk's group target, read as dfgk's panel reads it: every number and
## boolean the object holds, in declaration order, a base class's fields first as
## JavaScript lists them (Godot lists the derived script's first). Its own state
## (a name with a leading underscore) is left out, where dfgk's Object.keys()
## would show it.
static func fields_of(target: Object, skip: PackedStringArray = PackedStringArray()) -> Array:
	var blocks: Array = [[]]
	for property in target.get_property_list():
		if property.usage & PROPERTY_USAGE_CATEGORY:
			blocks.push_front([])
			continue
		if not (property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		if not (property.type in [TYPE_FLOAT, TYPE_INT, TYPE_BOOL]):
			continue
		var name := String(property.name)
		if name.begins_with("_") or name in skip:
			continue
		(blocks[0] as Array).append({label = name, target = target, property = name, default = target.get(name)})
	var out: Array = []
	for block: Array in blocks:
		out.append_array(block)
	return out

## Static vars of `script` named in `names`, labelled in lower case. A script's
## property list does not hold its static vars, so they are named here.
static func static_fields(script: GDScript, names: PackedStringArray) -> Array:
	var out: Array = []
	for name in names:
		assert(typeof(script.get(name)) in [TYPE_FLOAT, TYPE_INT, TYPE_BOOL], "%s is not a static dial" % name)
		var key := "%s:%s" % [script.resource_path, name]
		if not _static_defaults.has(key):
			_static_defaults[key] = script.get(name)
		out.append({label = name.to_lower(), target = script, property = name, default = _static_defaults[key]})
	return out

func _registered() -> void:
	if on_registered.is_valid():
		on_registered.call()

func _restore(control: Dictionary) -> void:
	if control.persist == "" or not keep:
		return
	_load()
	if not _saved.has_section_key(SECTION, control.persist):
		return
	var saved: Variant = _saved.get_value(SECTION, control.persist)
	var now: Variant = (control.get as Callable).call()
	if control.has("options"):
		if saved is String and saved in control.options and saved != now:
			(control.set as Callable).call(saved)
	elif saved is bool and saved != now:
		(control.set as Callable).call(saved)

func _store(key: String, value: Variant) -> void:
	_load()
	_saved.set_value(SECTION, key, value)

func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_saved.load(prefs_path)

func _save() -> void:
	if not keep:
		return
	_saved.save(prefs_path)
