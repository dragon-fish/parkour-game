class_name Story
extends RefCounted

## The chapters in the order they are played. The main menu's own list also holds
## debug levels and can be rearranged; what follows what is decided here only. The
## tutorial is not one of them: it has no end to go on from.
const CHAPTERS: Array[String] = [
	"res://scenes/local_debug_levels/mirrors_edge/sp01a_edge.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp01b_escape.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp02_stormdrain.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp03_cranes.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp04_subway.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp05_mall.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp06_factory.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp07_boat.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp08_convoy.tscn",
	"res://scenes/local_debug_levels/mirrors_edge/sp09_scraper.tscn",
]


## What each is called, in the same order.
const TITLES: Array[String] = ["序章 - 边缘", "第一章 - 飞翔", "第二章 - 阿杰", "第三章 - 炽热", "第四章 - 火绳",
	"第五章 - 新伊甸", "第六章 - 克虏格", "第七章 - 船", "第八章 - 凯特", "第九章 - 沙德"]


static func title(scene: String) -> String:
	var at := CHAPTERS.find(ResourceUID.ensure_path(scene))
	return TITLES[at] if at >= 0 else scene.get_file().get_basename()


static func is_last(scene: String) -> bool:
	return ResourceUID.ensure_path(scene) == CHAPTERS[-1]


static func has(scene: String) -> bool:
	return CHAPTERS.has(ResourceUID.ensure_path(scene))


## The chapter after `scene`, or "" after the last one, for a level outside the
## story, and where the next chapter is not on this machine.
static func next_after(scene: String) -> String:
	var at := CHAPTERS.find(ResourceUID.ensure_path(scene))
	if at < 0 or at + 1 >= CHAPTERS.size():
		return ""
	return CHAPTERS[at + 1] if ResourceLoader.exists(CHAPTERS[at + 1]) else ""
