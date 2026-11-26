extends Node
## Local save (best score, run count, tutorial flag). Offline-only by design.

const PATH := "user://save.cfg"

var best_score := 0
var best_distance := 0
var runs := 0
var tutorial_done := false
var ads_removed := false  # set by the Remove Ads purchase (week 3)


func _ready() -> void:
	load_data()


func load_data() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	best_score = int(cf.get_value("stats", "best_score", 0))
	best_distance = int(cf.get_value("stats", "best_distance", 0))
	runs = int(cf.get_value("stats", "runs", 0))
	tutorial_done = bool(cf.get_value("flags", "tutorial_done", false))
	ads_removed = bool(cf.get_value("flags", "ads_removed", false))


func save_data() -> void:
	var cf := ConfigFile.new()
	cf.set_value("stats", "best_score", best_score)
	cf.set_value("stats", "best_distance", best_distance)
	cf.set_value("stats", "runs", runs)
	cf.set_value("flags", "tutorial_done", tutorial_done)
	cf.set_value("flags", "ads_removed", ads_removed)
	cf.save(PATH)


## Records a finished run. Returns true if it set a new best score.
func record_run(score: int, distance_m: int) -> bool:
	runs += 1
	var is_best := score > best_score
	if is_best:
		best_score = score
	best_distance = maxi(best_distance, distance_m)
	save_data()
	return is_best
