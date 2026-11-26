extends Node
## Local stand-in for Firebase / GameAnalytics.
## Day 2: swap the body of event() for the real SDK call; keep the API so game code doesn't change.
## Playtest logs land in user://events.log (one JSON object per line).

const LOG_PATH := "user://events.log"

var enabled := true
var session_id := ""


func _ready() -> void:
	session_id = "%d-%d" % [int(Time.get_unix_time_from_system()), randi() % 10000]


func event(name: String, params: Dictionary = {}) -> void:
	if not enabled:
		return
	var rec: Dictionary = {"t": Time.get_unix_time_from_system(), "session": session_id, "event": name}
	rec.merge(params)
	var line := JSON.stringify(rec)
	print("[analytics] ", line)
	var mode := FileAccess.READ_WRITE if FileAccess.file_exists(LOG_PATH) else FileAccess.WRITE
	var f := FileAccess.open(LOG_PATH, mode)
	if f:
		f.seek_end()
		f.store_line(line)
