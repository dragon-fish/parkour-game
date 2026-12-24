class_name RecordStore
extends RefCounted

# The player's best times. Same static shape as ProgressStore, in a file of its own: a
# new game overwrites the save, and must not take these with it.

## Injectable for tests, as ProgressStore.path is.
static var path := "user://records.cfg"

const _RUN := "run"
const _CHAPTERS := "chapters"
const _STRETCHES := "stretches"


## {time, deaths, date}, or {} before the first one.
static func best_run() -> Dictionary:
	return _open().get_value(_RUN, "best", {})


## {time, deaths, date, arrivals}, or {}.
static func best_chapter(scene: String) -> Dictionary:
	return _open().get_value(_CHAPTERS, _id(scene), {})


## Every stretch of a chapter: {from, from_name, to, to_name, time, date}, in the order
## they were first run.
static func stretches(scene: String) -> Array:
	return (_open().get_value(_STRETCHES, _id(scene), {}) as Dictionary).values()


## Each add_ takes what RunClock reports and answers {counted, best, before}: whether
## it can be a record at all, whether it is one, and the time it had to beat (-1 for none).
static func add_run(result: Dictionary) -> Dictionary:
	return _add(_RUN, "best", result, ["time", "deaths"])


static func add_chapter(result: Dictionary) -> Dictionary:
	return _add(_CHAPTERS, _id(result.scene), result, ["time", "deaths", "arrivals"])


static func add_stretch(scene: String, stretch: Dictionary) -> void:
	if stretch.is_empty() or stretch.assisted:
		return
	var cfg := _open()
	var known: Dictionary = cfg.get_value(_STRETCHES, _id(scene), {})
	var key := "%s>%s" % [stretch.from, stretch.to]
	if known.has(key) and known[key].time <= stretch.time:
		return
	var kept := stretch.duplicate()
	kept.erase("assisted")
	kept.date = _today()
	known[key] = kept
	cfg.set_value(_STRETCHES, _id(scene), known)
	cfg.save(path)


static func _add(section: String, key: String, result: Dictionary, fields: Array[String]) -> Dictionary:
	var cfg := _open()
	var before: float = (cfg.get_value(section, key, {}) as Dictionary).get("time", -1.0)
	var counted: bool = result.whole and not result.assisted
	var best: bool = counted and (before < 0.0 or result.time < before)
	if best:
		var kept := {date = _today()}
		for field in fields:
			kept[field] = result[field]
		cfg.set_value(section, key, kept)
		cfg.save(path)
	return {counted = counted, best = best, before = before}


static func _open() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load(path)
	return cfg


## The file's name: a chapter moved to another folder keeps its records.
static func _id(scene: String) -> String:
	return ResourceUID.ensure_path(scene).get_file().get_basename()


static func _today() -> String:
	return Time.get_date_string_from_system()
