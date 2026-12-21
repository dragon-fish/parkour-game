class_name DfLines
extends RefCounted

# dfgk mods/lines/index.ts installLines.
#
# THE MOD'S ONE INSTALL POINT. dfgk ships the lines moves as an optional mod on
# the default move set (engine mods.ts `lines`, on in the sandbox): installing
# registers one move per kind of line the level has, each CLAIMED, so the
# machine offers it the body every tick ahead of the current move. Nothing is
# added to DfMoveRegistry.parkour() or to DfAffordances: a lines move is never
# asked for in an order table.
#
# Keeps the registered moves stable across rereads: refresh() reads `lines`
# again (the caller refills that same Array in place), a record seen before
# keeps its path and the path its cooldown. reset() clears the cooldowns (on
# respawn: hand it to DfCharacter.on_reset); uninstall() takes every lines move
# off the character.
#
# Where a PKG level's lines come from is DfLevelLines.

var _character
var _lines: Array
var _paths: Array = []
## kind -> Array of DfLinePath, shared with that kind's move.
var _groups := {}
var _undo: Array[Callable] = []

static func install(character, lines: Array) -> DfLines:
	var out := DfLines.new()
	out._character = character
	out._lines = lines
	out.refresh()
	return out

## Reads `lines` again. Records seen before keep their paths.
func refresh() -> void:
	var next: Array = []
	for record: Dictionary in _lines:
		var kept: DfLinePath = null
		for p: DfLinePath in _paths:
			if is_same(p.line, record):
				kept = p
				break
		if kept == null:
			kept = DfLinePath.new(record)
			if not kept.valid:
				continue
		next.append(kept)
	_paths.clear()
	_paths.append_array(next)
	for group: Array in _groups.values():
		group.clear()
	for p: DfLinePath in _paths:
		var kind := String(p.line["kind"])
		# The kinds ported so far.
		if not kind in ["ladder", "balance", "ledge", "swing"]:
			continue
		if not _groups.has(kind):
			var group: Array = []
			_groups[kind] = group
			var move: DfMove
			match kind:
				"ladder":
					move = DfLadderMove.new(_character, group)
				"swing":
					move = DfSwingMove.new(_character, group, _paths)
				_:
					move = DfFootLineMove.new(_character, group,
						MoveNames.BALANCE if kind == "balance" else MoveNames.LEDGE_WALK)
			_undo.append(_character.moves.register(move))
			_undo.append(_character.moves.claim(move.name))
		(_groups[kind] as Array).append(p)

## Every line can be caught again at once.
func reset() -> void:
	for p: DfLinePath in _paths:
		p.ready_at = 0

## Takes every lines move off the character. A move that has the body finishes
## first.
func uninstall() -> void:
	while not _undo.is_empty():
		var off: Callable = _undo.pop_back()
		off.call()

## The paths now in use, for presentation and debugging.
var paths: Array:
	get:
		return _paths
