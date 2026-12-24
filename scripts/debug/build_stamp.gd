class_name BuildStamp
extends RefCounted

# When this run started and from which code: "20261222-224107-15d66d9", with
# "-dirty" after it when tracked files had uncommitted changes, so that a
# screenshot of a bug says what it was taken in. The time tells two dirty runs
# of one commit apart.
#
# READ ONCE, AT STARTUP, and kept: the files go on changing under a running
# game, and what it runs is what it loaded. PauseUi, the first autoload, asks for it.
#
# Empty in an exported build, which has no repository, and in a headless run.

static var _text := ""
static var _read := false

static func text() -> String:
	if not _read:
		_read = true
		if OS.has_feature("editor") and DisplayServer.get_name() != "headless":
			_text = _from_git()
	return _text

static func _from_git() -> String:
	var hash := _git(["rev-parse", "--short", "HEAD"])
	if hash == "":
		return ""
	# project.godot is left out: the editor reorders its sections whenever it
	# opens the project, and every run would read dirty for that alone.
	var changed := _git(["status", "--porcelain", "--untracked-files=no", "--ignore-submodules=untracked",
		"--", ".", ":(exclude)project.godot"])
	var now := Time.get_datetime_dict_from_system()
	return "%04d%02d%02d-%02d%02d%02d-%s%s" % [now.year, now.month, now.day, now.hour, now.minute, now.second,
		hash, "" if changed == "" else "-dirty"]

static func _git(arguments: Array) -> String:
	var output: Array = []
	var command := PackedStringArray(["--no-optional-locks", "-C", ProjectSettings.globalize_path("res://")])
	command.append_array(PackedStringArray(arguments))
	if OS.execute("git", command, output) != 0 or output.is_empty():
		return ""
	return String(output[0]).strip_edges()
