class_name DfStubMove
extends DfMove

# dfgk packages/parkour/test/machine.test.ts stub(): a move under a given name
# that holds the body still and leaves when told to, for showing the machine's
# own rules. Made with make(), which returns {kind, log}: `kind` is the move
# script to register, `log` records what was asked and entered, and setting
# log.next (and log.payload) tells the move where to go on its next tick.

## name -> {grounded, accepts: Callable(self, from) -> bool, config, log}
static var specs := {}

var _spec: Dictionary

func _init(p_character, stub_name: StringName) -> void:
	super(p_character)
	_spec = specs[stub_name]
	name = stub_name
	enters_grounded = _spec.grounded
	cfg = _spec.config

static func make(stub_name: StringName, options: Dictionary = {}) -> Dictionary:
	var log := {asked = [], entered = [], next = &"", payload = null}
	specs[stub_name] = {
		grounded = options.get("grounded", false),
		accepts = options.get("accepts", Callable()),
		config = options.get("config", DfMoveConfig.new()),
		log = log,
	}
	var script := GDScript.new()
	script.source_code = "extends DfStubMove\nfunc _init(c) -> void:\n\tsuper(c, &\"%s\")\n" % stub_name
	script.reload()
	return {kind = script, log = log}

func offer(from: DfMove) -> bool:
	_spec.log.asked.append(from.name)
	var accepts: Callable = _spec.accepts
	return true if accepts.is_valid() and accepts.call(self, from) else refuse("stub says no")

func enter(from: StringName, payload: Variant = null) -> void:
	_spec.log.entered.append({from = from, payload = payload})

func tick(_dt: float) -> StringName:
	var log: Dictionary = _spec.log
	var next: StringName = log.next
	log.next = &""
	if next != &"" and log.payload != null:
		return hand_to(next, log.payload)
	return next
