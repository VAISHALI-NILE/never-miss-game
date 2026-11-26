class_name AdPolicy
extends RefCounted
## The player-friendly ad rules from the MVP blueprint, as pure functions so tests can pin them.
## Change a rule here, then run tests/ad_policy_test.tscn.

const INTERSTITIAL_MIN_RUNS := 3        # no interstitial until 3 runs this session have finished
const INTERSTITIAL_GAP_S := 180.0       # at most one interstitial every 3 minutes
const AFTER_REWARDED_GAP_S := 180.0     # none within 3 minutes of a rewarded ad the player chose
const REVIVE_MIN_DISTANCE_M := 100      # don't offer revives for early deaths
const REVIVE_MIN_FRACTION_OF_BEST := 0.5
const REVIVE_OFFER_S := 4.0             # how long the revive offer stays up


static func interstitial_allowed(now_s: float, runs_finished: int, last_interstitial_s: float,
		last_rewarded_s: float, new_best: bool, revived_this_run: bool, ads_removed: bool) -> bool:
	if ads_removed or new_best or revived_this_run:
		return false
	if runs_finished < INTERSTITIAL_MIN_RUNS:
		return false
	if now_s - last_interstitial_s < INTERSTITIAL_GAP_S:
		return false
	if now_s - last_rewarded_s < AFTER_REWARDED_GAP_S:
		return false
	return true


static func revive_allowed(distance_m: int, score: int, best_score: int, already_revived: bool) -> bool:
	if already_revived or distance_m < REVIVE_MIN_DISTANCE_M:
		return false
	return float(score) >= float(best_score) * REVIVE_MIN_FRACTION_OF_BEST
