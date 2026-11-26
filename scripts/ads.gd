extends Node
## AdMob wrapper around the Poing Studios plugin. Game code talks only to this node.
## - Android: Google UMP consent first, then MobileAds init, then preloads one rewarded + one interstitial.
## - Editor/desktop runs: the plugin's mock ads (fake full-screen ad, reward after 8 s).
## - Headless runs (tests, CI): ads are disabled.
## Debug builds ALWAYS use Google's public test units. Real units are used only in release builds,
## and only once REAL_* below are filled in (clicking your own real ads gets AdMob accounts banned).

signal rewarded_ready_changed(ready: bool)

const TEST_REWARDED_ANDROID := "ca-app-pub-3940256099942544/5224354917"
const TEST_INTERSTITIAL_ANDROID := "ca-app-pub-3940256099942544/1033173712"
const REAL_REWARDED_ANDROID := ""        # TODO: from the AdMob console once the account exists
const REAL_INTERSTITIAL_ANDROID := ""    # TODO
const RETRY_DELAYS_S := [2.0, 8.0, 30.0, 60.0]

var enabled := false
var initialized := false
var _rewarded: RewardedAd
var _interstitial: InterstitialAd
var _rewarded_loading := false
var _interstitial_loading := false
var _rewarded_fails := 0
var _interstitial_fails := 0
var _last_interstitial_s := -1.0e9
var _last_rewarded_s := -1.0e9
var _showing := false
var _reward_earned := false
var _rewarded_placement := ""
var _rewarded_done := Callable()
var _interstitial_done := Callable()


func _ready() -> void:
	var platform_ok := OS.get_name() == "Android" or OS.has_feature("editor")
	var opted_out := "--no-ads" in OS.get_cmdline_user_args()
	enabled = platform_ok and DisplayServer.get_name() != "headless" and not opted_out
	if not enabled:
		return
	if OS.get_name() == "Android":
		_request_consent()
	else:
		_init_ads()  # the plugin has no desktop UMP mock


func is_rewarded_ready() -> bool:
	return enabled and _rewarded != null and not _showing


## Shows a rewarded ad. on_done(earned: bool) is always called once when the ad closes.
## Returns false (and does not call on_done) if no ad is ready.
func show_rewarded(placement: String, on_done: Callable) -> bool:
	if not is_rewarded_ready():
		Analytics.event("rewarded_unavailable", {"placement": placement})
		_load_rewarded()
		return false
	_showing = true
	_reward_earned = false
	_rewarded_placement = placement
	_rewarded_done = on_done
	Analytics.event("rewarded_show", {"placement": placement})
	var listener := OnUserEarnedRewardListener.new()
	listener.on_user_earned_reward = func(_item: RewardedItem) -> void:
		_reward_earned = true
	_rewarded.show(listener)
	return true


## Shows an interstitial only if AdPolicy allows it and one is loaded.
## Returns true if an ad is now showing; on_done() is called when it closes.
func maybe_show_interstitial(runs_finished: int, new_best: bool, revived: bool, on_done: Callable) -> bool:
	if not enabled or _showing:
		return false
	var allowed := AdPolicy.interstitial_allowed(_now(), runs_finished, _last_interstitial_s,
			_last_rewarded_s, new_best, revived, SaveData.ads_removed)
	if not allowed:
		return false
	if _interstitial == null:
		_load_interstitial()
		return false
	_showing = true
	_interstitial_done = on_done
	_last_interstitial_s = _now()
	Analytics.event("interstitial_shown", {"runs_finished": runs_finished})
	_interstitial.show()
	return true


# ---------------------------------------------------------------- consent + init

func _request_consent() -> void:
	var params := ConsentRequestParameters.new()
	if OS.is_debug_build():
		# Emulators are UMP test devices automatically, so debug builds show the EEA form there.
		var dbg := ConsentDebugSettings.new()
		dbg.debug_geography = DebugGeography.Values.EEA
		params.consent_debug_settings = dbg
	UserMessagingPlatform.consent_information.update(params, _on_consent_updated, _on_consent_failed)


func _on_consent_updated() -> void:
	var info := UserMessagingPlatform.consent_information
	var status := info.get_consent_status()
	Analytics.event("consent_status", {"status": ConsentInformation.ConsentStatus.keys()[status]})
	if info.get_is_consent_form_available() and status == ConsentInformation.ConsentStatus.REQUIRED:
		UserMessagingPlatform.load_consent_form(
			func(form: ConsentForm) -> void:
				form.show(func(_err: FormError) -> void: _init_ads()),
			func(err: FormError) -> void:
				_log("consent form load failed: %s" % err.message)
				_init_ads())
	else:
		_init_ads()


func _on_consent_failed(err: FormError) -> void:
	_log("consent update failed: %s" % err.message)
	_init_ads()


func _init_ads() -> void:
	if initialized:
		return
	initialized = true
	var listener := OnInitializationCompleteListener.new()
	listener.on_initialization_complete = func(_status: InitializationStatus) -> void:
		_log("initialized")
		Analytics.event("ads_initialized", {"platform": OS.get_name()})
		_load_rewarded()
		_load_interstitial()
	MobileAds.initialize(listener)


# ---------------------------------------------------------------- loading

func _load_rewarded() -> void:
	if not initialized or _rewarded != null or _rewarded_loading:
		return
	_rewarded_loading = true
	var cb := RewardedAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: RewardedAd) -> void:
		_rewarded_loading = false
		_rewarded_fails = 0
		_rewarded = ad
		var fc := FullScreenContentCallback.new()
		fc.on_ad_dismissed_full_screen_content = func() -> void: _rewarded_closed()
		fc.on_ad_failed_to_show_full_screen_content = func(e: AdError) -> void:
			Analytics.event("ad_show_failed", {"format": "rewarded", "code": e.code, "msg": e.message})
			_rewarded_closed()
		ad.full_screen_content_callback = fc
		Analytics.event("ad_loaded", {"format": "rewarded"})
		rewarded_ready_changed.emit(true)
	cb.on_ad_failed_to_load = func(e: LoadAdError) -> void:
		_rewarded_loading = false
		Analytics.event("ad_load_failed", {"format": "rewarded", "code": e.code, "msg": e.message})
		_retry_later(_load_rewarded, _rewarded_fails)
		_rewarded_fails += 1
	RewardedAdLoader.new().load(_unit(TEST_REWARDED_ANDROID, REAL_REWARDED_ANDROID), AdRequest.new(), cb)


func _load_interstitial() -> void:
	if not initialized or _interstitial != null or _interstitial_loading:
		return
	_interstitial_loading = true
	var cb := InterstitialAdLoadCallback.new()
	cb.on_ad_loaded = func(ad: InterstitialAd) -> void:
		_interstitial_loading = false
		_interstitial_fails = 0
		_interstitial = ad
		var fc := FullScreenContentCallback.new()
		fc.on_ad_dismissed_full_screen_content = func() -> void: _interstitial_closed()
		fc.on_ad_failed_to_show_full_screen_content = func(e: AdError) -> void:
			Analytics.event("ad_show_failed", {"format": "interstitial", "code": e.code, "msg": e.message})
			_interstitial_closed()
		ad.full_screen_content_callback = fc
		Analytics.event("ad_loaded", {"format": "interstitial"})
	cb.on_ad_failed_to_load = func(e: LoadAdError) -> void:
		_interstitial_loading = false
		Analytics.event("ad_load_failed", {"format": "interstitial", "code": e.code, "msg": e.message})
		_retry_later(_load_interstitial, _interstitial_fails)
		_interstitial_fails += 1
	InterstitialAdLoader.new().load(_unit(TEST_INTERSTITIAL_ANDROID, REAL_INTERSTITIAL_ANDROID), AdRequest.new(), cb)


# ---------------------------------------------------------------- closing

func _rewarded_closed() -> void:
	# The reward callback can arrive just after the dismiss callback on some devices; wait briefly.
	await get_tree().create_timer(0.15).timeout
	_showing = false
	if _rewarded:
		_rewarded.destroy()
	_rewarded = null
	rewarded_ready_changed.emit(false)
	if _reward_earned:
		_last_rewarded_s = _now()
	Analytics.event("rewarded_complete" if _reward_earned else "rewarded_skipped", {"placement": _rewarded_placement})
	var done := _rewarded_done
	_rewarded_done = Callable()
	if done.is_valid():
		done.call(_reward_earned)
	_load_rewarded()


func _interstitial_closed() -> void:
	_showing = false
	if _interstitial:
		_interstitial.destroy()
	_interstitial = null
	var done := _interstitial_done
	_interstitial_done = Callable()
	if done.is_valid():
		done.call()
	_load_interstitial()


# ---------------------------------------------------------------- shutdown

## Editor/desktop only: the plugin's mock ads are Nodes held in static vars. If those statics still
## point at them when the scene tree frees them at quit, Godot crashes on exit (0xC0000005).
## Dropping the references first gives a clean exit. Not needed on Android (real singletons).
func _exit_tree() -> void:
	if OS.get_name() == "Android" or not OS.has_feature("editor"):
		return
	_rewarded = null
	_interstitial = null
	MobileAds._current_on_initialization_complete_listener = null  # holds a lambda bound to this node
	MobileAds._plugin = null
	RewardedAd._plugin = null
	RewardedAdLoader._plugin = null
	InterstitialAd._plugin = null
	InterstitialAdLoader._plugin = null
	var factory: Script = load("res://addons/admob/internal/mock/mock_admob_factory.gd")
	var mocks: Dictionary = factory.get("_mocks")
	mocks.clear()  # the tree frees the mock nodes themselves


# ---------------------------------------------------------------- helpers

func _unit(test_id: String, real_id: String) -> String:
	if OS.is_debug_build() or real_id.is_empty():
		return test_id
	return real_id


func _retry_later(fn: Callable, fails: int) -> void:
	var delay: float = RETRY_DELAYS_S[mini(fails, RETRY_DELAYS_S.size() - 1)]
	get_tree().create_timer(delay).timeout.connect(fn)


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _log(msg: String) -> void:
	print("[ads] ", msg)
