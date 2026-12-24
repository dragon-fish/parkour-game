class_name RunClock
extends RefCounted

# What a chapter, and the playthrough it belongs to, has cost so far: seconds and
# deaths. The rules only -- the Arena feeds it one physics tick at a time, RecordStore
# keeps what it reports. Spec: docs/superpowers/specs/2026-12-24-run-timer-design.md.

## `from` before the first checkpoint, and `to` past the last one.
const START := ""
const END := "<end>"

## The clock of the chapter now loaded or loading, or null for a level that is not
## timed. Static: it outlives the menu, the level and the change between two chapters.
static var current: RunClock = null

## The chapter being timed, a scene path.
var scene := ""
## Whether this is the saved playthrough, as opposed to a chapter picked from the list.
var saved := false

## The playthrough's own totals, and whether they cover it from its first step.
var run_time := 0.0
var run_deaths := 0
var run_whole := false
var run_assisted := false

## This chapter's, and whether they cover it from its first step.
var time := 0.0
var deaths := 0
var whole := false
var assisted := false
## Checkpoint -> seconds on the chapter's clock when it was first reached.
var arrivals := {}
## Where the stretch now being run began, and when.
var from := START
var from_name := "起点"
var from_time := 0.0

## Stopped until the player does something: see tick().
var waiting := true
## Over with this level, though it still runs under the curtain: nothing counts any more.
var stopped := false
## Whether the last tick was timed: the display blinks while it was not.
var running := false
## Ticks left in which a press does not start the clock: one made during a scene is
## read by the player only once the scene is over.
var _stale := 0
const STALE_TICKS := 2
## Seconds of a fall out of control, owed back if the body lives.
var _held := 0.0
var _died := false


static func visit(chapter: String) -> RunClock:
	var clock := RunClock.new()
	clock.scene = chapter
	clock.whole = true
	return clock


static func new_game(chapter: String) -> RunClock:
	var clock := visit(chapter)
	clock.saved = true
	clock.run_whole = true
	return clock


## The save picked up again. One with no clock of its own, or one of another chapter,
## is timed from here on; `at_start` says that is still the chapter's first step.
static func resume(chapter: String, state: Dictionary, at_start: bool) -> RunClock:
	var clock := RunClock.new()
	clock.scene = chapter
	clock.saved = true
	clock.whole = at_start
	if state.get("scene", "") == chapter:
		for key in _KEPT:
			clock.set(key, state.get(key, clock.get(key)))
		clock.arrivals = clock.arrivals.duplicate()
	return clock


const _KEPT: Array[String] = ["run_time", "run_deaths", "run_whole", "run_assisted", "time", "deaths",
	"whole", "assisted", "arrivals", "from", "from_name", "from_time"]

func to_dict() -> Dictionary:
	var state := {scene = scene}
	for key in _KEPT:
		state[key] = get(key)
	state.arrivals = arrivals.duplicate()
	return state


## One physics tick. `acting`: a move key is down. `locked`: the player has no say over
## the body -- a scene, a death, a curtain. `falling`: control is lost in the air.
func tick(delta: float, acting: bool, locked: bool, falling: bool, alive: bool) -> void:
	running = false
	if stopped or _died:
		return
	if locked:
		_stale = STALE_TICKS
		return
	if waiting:
		if _stale > 0:
			_stale -= 1
			return
		if not acting:
			return
		waiting = false
	if falling:
		_held += delta
		return
	if not alive:
		return
	time += delta + _held
	run_time += delta + _held
	_held = 0.0
	running = true


## A life given up or lost, once per life. False when it does not count.
func die() -> bool:
	_held = 0.0
	if waiting or _died or stopped:
		return false
	_died = true
	deaths += 1
	run_deaths += 1
	return true


func respawned() -> void:
	_died = false
	_held = 0.0


## The chapter from its first step again. The playthrough keeps what it has cost.
func restart() -> void:
	die()
	_begin_chapter()


func advance(chapter: String) -> void:
	scene = chapter
	_begin_chapter()


func _begin_chapter() -> void:
	respawned()
	time = 0.0
	deaths = 0
	whole = true
	assisted = false
	arrivals = {}
	from = START
	from_name = "起点"
	from_time = 0.0
	waiting = true


## A developer's tool was used: nothing timed over it is a record.
func assist() -> void:
	assisted = true
	run_assisted = true


## A checkpoint taken: the stretch it ends, or {} when it was reached before.
func reach(key: String, label: String) -> Dictionary:
	if key == START or arrivals.has(key):
		return {}
	arrivals[key] = time
	# Standing in one before the first step is no stretch, and the next still begins
	# at the start -- of the chapter, or of what is timed when a save had no clock.
	if waiting:
		if not whole:
			from = key
			from_name = label
			from_time = time
		return {}
	var stretch := _stretch_to(key, label)
	from = key
	from_name = label
	from_time = time
	return stretch


## The chapter's result, and the stretch to its end.
func finish() -> Dictionary:
	time += _held
	run_time += _held
	_held = 0.0
	return {scene = scene, time = time, deaths = deaths, whole = whole, assisted = assisted,
		arrivals = arrivals.duplicate(), stretch = _stretch_to(END, "终点")}


func run_result() -> Dictionary:
	return {time = run_time, deaths = run_deaths, whole = run_whole, assisted = run_assisted}


func _stretch_to(key: String, label: String) -> Dictionary:
	return {from = from, from_name = from_name, to = key, to_name = label, time = time - from_time, assisted = assisted}


## 1:02:03.45, or 2:03.45 under an hour. Cut, not rounded: 59.999 is not a minute.
static func format(seconds: float) -> String:
	var hundredths := int(maxf(seconds, 0.0) * 100.0 + 0.0001)
	@warning_ignore("integer_division")
	var minutes := hundredths / 6000
	var rest := "%02d.%02d" % [hundredths / 100 % 60, hundredths % 100]
	@warning_ignore("integer_division")
	return "%d:%02d:%s" % [minutes / 60, minutes % 60, rest] if minutes >= 60 else "%d:%s" % [minutes, rest]


## +2.31 or -0.40, for one time against another.
static func format_difference(seconds: float) -> String:
	return ("-" if seconds < 0.0 else "+") + (("%.2f" % absf(seconds)) if absf(seconds) < 60.0 else format(absf(seconds)))
