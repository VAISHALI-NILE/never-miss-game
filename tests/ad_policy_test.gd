extends Node
## Pins the player-friendly ad rules (scripts/ad_policy.gd).
##   Godot_console.exe --headless --path . res://tests/ad_policy_test.tscn

var _fails := 0


func _ready() -> void:
	var t := 1000.0
	var never := -1.0e9
	# interstitial_allowed(now, runs_finished, last_inter, last_rewarded, new_best, revived, ads_removed)
	_check("blocked before 3 finished runs", not AdPolicy.interstitial_allowed(t, 2, never, never, false, false, false))
	_check("allowed after 3 finished runs", AdPolicy.interstitial_allowed(t, 3, never, never, false, false, false))
	_check("blocked within 3 min of last interstitial", not AdPolicy.interstitial_allowed(t, 9, t - 179.0, never, false, false, false))
	_check("allowed 3 min after last interstitial", AdPolicy.interstitial_allowed(t, 9, t - 180.0, never, false, false, false))
	_check("blocked within 3 min of a rewarded ad", not AdPolicy.interstitial_allowed(t, 9, never, t - 60.0, false, false, false))
	_check("blocked after a new best", not AdPolicy.interstitial_allowed(t, 9, never, never, true, false, false))
	_check("blocked after a revive", not AdPolicy.interstitial_allowed(t, 9, never, never, false, true, false))
	_check("blocked when ads removed", not AdPolicy.interstitial_allowed(t, 9, never, never, false, false, true))
	# revive_allowed(distance_m, score, best, already_revived)
	_check("no revive for early deaths", not AdPolicy.revive_allowed(50, 500, 0, false))
	_check("revive at 50% of best", AdPolicy.revive_allowed(150, 500, 1000, false))
	_check("no revive under 50% of best", not AdPolicy.revive_allowed(150, 499, 1000, false))
	_check("one revive per run", not AdPolicy.revive_allowed(500, 5000, 1000, true))
	_check("revive allowed with no best yet", AdPolicy.revive_allowed(120, 300, 0, false))
	print("AD POLICY: ", "PASS" if _fails == 0 else "FAIL (%d)" % _fails)
	get_tree().quit(_fails)


func _check(name: String, ok: bool) -> void:
	if not ok:
		_fails += 1
	print("  %s  %s" % ["ok  " if ok else "FAIL", name])
