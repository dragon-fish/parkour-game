class_name ProgressStore
extends RefCounted

# What the player has already been through. Same static, stateless shape as
# SettingsStore (scripts/ui/settings_store.gd) and it lives beside it for
# that reason -- this class is never instantiated.
#
# A KEY MISSING FROM defaults() IS SILENTLY DROPPED by load_progress(), which
# only copies keys it already knows about. Add the key here first, always.

## Injectable rather than a const, for the same reason SettingsStore.path is:
## a test points this at its own file so the suite never reads, writes or
## deletes the player's real progress.
static var path := "user://progress.cfg"

const _SECTION := "progress"

## True when the next visit to the front door goes straight into the tutorial
## instead of opening the menu.
##
## PER SESSION AND NEVER WRITTEN TO DISK. The settings row that sets it is a
## request to play the tutorial now; persisted, it would send the player back
## into the tutorial on every launch with no way out.
static var replay_requested: bool = false

## Whether the tutorial is offered at all. While it is unfinished work this is
## false: every launch opens the menu, 回主菜单 is on the pause menu from the
## start, and the settings page has no row to replay it. Only the routing is
## switched off -- level_0 and the progress key are untouched, so turning this
## back on restores the whole flow. A var, not a const, so the tests of that
## flow can switch it on for themselves.
static var tutorial_enabled: bool = false

## Whether the level now playing writes the save. Set by whatever starts a level
## for the player (the menu, the end of a chapter), so a level opened from the
## editor, a test or a tool leaves the player's save alone.
static var recording: bool = false

## The checkpoint the next Arena starts at, as a path from its root. One-shot: the
## Arena clears it.
static var resume_checkpoint: String = ""

## The full progress blob with every key at its shipped default.
static func defaults() -> Dictionary:
	return {
		tutorial_finished = false,
		save_scene = "",
		save_checkpoint = "",
		# RunClock.to_dict() of the saved playthrough.
		run = {},
	}

## Reads the blob from disk, merging in defaults() for any key the file is
## missing -- including "no file at all", which is every first launch.
static func load_progress() -> Dictionary:
	var progress := defaults()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return progress
	for key in progress:
		progress[key] = cfg.get_value(_SECTION, key, progress[key])
	return progress

static func save_progress(progress: Dictionary) -> void:
	var cfg := ConfigFile.new()
	for key in progress:
		cfg.set_value(_SECTION, key, progress[key])
	cfg.save(path)

## The one question the pause menu, the front door and the tutorial level all
## ask, answered in one place.
static func tutorial_finished() -> bool:
	return bool(load_progress().get("tutorial_finished", false))

## Records the tutorial as finished, keeping every other key already on disk.
static func mark_tutorial_finished() -> void:
	var progress := load_progress()
	progress.tutorial_finished = true
	save_progress(progress)

## Whether there is a save, and its chapter is on this machine.
static func has_save() -> bool:
	var scene := str(load_progress().save_scene)
	return scene != "" and ResourceLoader.exists(scene)

## `checkpoint` is a path from the level's root; empty is the level's own spawn. The
## playthrough's clock is written with it.
static func save_at(scene: String, checkpoint: String) -> void:
	var progress := load_progress()
	progress.save_scene = scene
	progress.save_checkpoint = checkpoint
	progress.run = _run_state()
	save_progress(progress)

## Writes the playthrough's clock alone, between two checkpoints.
static func save_run() -> void:
	if not recording:
		return
	var progress := load_progress()
	progress.run = _run_state()
	save_progress(progress)

## The story is over: there is nothing left to continue. Recording stops with it: the
## level still runs under the curtain, and a checkpoint touched there would bring the
## save back.
static func end_run() -> void:
	recording = false
	var progress := load_progress()
	progress.merge({save_scene = "", save_checkpoint = "", run = {}}, true)
	save_progress(progress)

static func _run_state() -> Dictionary:
	return RunClock.current.to_dict() if RunClock.current != null and RunClock.current.saved else {}

## Called by whatever starts a level for the player, before it loads. `saved` is the
## playthrough the save belongs to; a chapter picked from the list is a visit: it
## leaves the save alone and leads on to nothing (PauseUi.complete_level()). `new_game`
## starts the playthrough's clock; without it, the save's is picked up.
static func begin_level(scene: String, checkpoint: String = "", saved: bool = true, new_game: bool = false) -> void:
	recording = saved and Story.has(scene)
	resume_checkpoint = checkpoint
	scene = ResourceUID.ensure_path(scene)
	if not Story.has(scene):
		RunClock.current = null
	elif not saved:
		RunClock.current = RunClock.visit(scene)
	elif new_game:
		RunClock.current = RunClock.new_game(scene)
	else:
		RunClock.current = RunClock.resume(scene, load_progress().run, checkpoint == "")
