# Near Miss — Week 1 prototype

Portrait, one-finger runner. **You can't steer, you can only slow down.**
Hold anywhere to brake (drains the meter ring, costs multiplier); release to run at full speed and grow the multiplier. Pass hazards close for NEAR MISS bonuses.

Godot 4.7 (GDScript, Compatibility renderer). All art is drawn in code, so no assets are needed yet.

## Run it

Open the folder in Godot 4.7 and press F5, or run it from a terminal:

```powershell
& "D:\Tools\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64.exe" --path D:\metaflow\runningGm
```

Desktop controls: left mouse or Space = hold. P or Esc = pause. Add `-- --autostart` to skip the menu.

## Balance test (headless)

Bots play 25 runs each. `never_brake` shows how far luck gets you. `lookahead` approximates a skilled player and fails the test if its median is under 300 m (that would mean hazards are unfair).

```powershell
& "D:\Tools\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe" --headless --path D:\metaflow\runningGm res://tests/sim.tscn
```

Last result: never_brake median about 21 m; lookahead median about 688 m (worst run 471 m). All 6 hazard types were reached.

## Layout

| File | What it holds |
| --- | --- |
| `scripts/main.gd` | Game states, input, braking/multiplier/score, spawner, drawing, HUD. **All tuning constants are at the top.** |
| `scripts/ui/game_ui.gd` | All screens as real Controls: HUD, menu, pause, 3-2-1 countdown, game over, revive offer. Signals back to `main.gd` |
| `scripts/ui/ui_theme.gd` | One place for colours, fonts (bold variation of the built-in font) and button/panel styles |
| `scripts/ui/icon_button.gd`, `ring_timer.gd` | Vector-drawn icons (no image assets) and the revive countdown ring |
| `scripts/hazard.gd` | The 6 hazard types (piston, laser, sweeper, rotor, pendulum, doors): geometry, collision, near-miss clearance, drawing |
| `scripts/save_data.gd` | Local save (best score, runs, tutorial flag) in `user://save.cfg` |
| `scripts/analytics.gd` | Local event log in `user://events.log`. On Day 2, swap in Firebase or GameAnalytics behind the same `event()` API |
| `tests/sim.gd` | Headless bot balance test |

On Windows, `user://` is `%APPDATA%\Godot\app_userdata\Near Miss\`.

## Tuning notes

- `BRAKE_RUNNER_SCALE` vs `BRAKE_HAZARD_SCALE` is the core ratio. Braking must slow you much more than the hazards, or you can't wait out a closed gate. At 0.25/0.60, even perfect bot play died on the first piston; it's now 0.15/0.75.
- Hazard types unlock at 0, 100, 200, 350, 500 and 700 m (`UNLOCK_M`). That's faster than the blueprint's pacing, so testers see every type. The first appearance of each type runs slowly (`INTRO_PERIOD_S`).
- Lasers were the dominant killer at a 50% on-time; it's now 40%.

## Day-5 fun gate (from the plan)

5+ people play cold, with no explanation, for 5 minutes each. Pass if 3 of 5 voluntarily start another run after time is up, and 3 of 5 discover braking without help. Copy each tester's `events.log` afterwards: run count, `brake_s`, `near_misses` and `cause` show where people struggle.

Fail → one tuning pass (Days 6–7). Still failing → pivot to Flipline (the spawner, save, analytics and UI carry over).

## Ads (Day 2)

- Plugin: [Poing Studios godot-admob-plugin](https://github.com/poingstudios/godot-admob-plugin) v5.1.0 (MIT) in `addons/admob/`, with Android binaries for Godot 4.7.2 in `addons/admob/android/bin/ads/`. Mediation adapters are not installed.
- `addons/admob/ios/bin/package.gd` is a marker file. Without it, the plugin downloads iOS binaries whenever the editor runs headless. Delete it only if you ever build for iOS.
- `scripts/ads.gd` (autoload `Ads`) is the only code that touches the plugin. On Android it runs Google UMP consent, initializes AdMob, then keeps one rewarded ad and one interstitial preloaded, retrying failed loads with backoff.
- `scripts/ad_policy.gd` holds the fair-ads rules, pinned by `tests/ad_policy_test.tscn`:
    - No interstitial until 3 runs this session have finished.
    - At most one interstitial every 3 minutes, and none within 3 minutes of a rewarded ad.
    - No interstitial after a new best or a revive.
    - Revive is offered once per run, for 4 seconds, only at 100 m or more and 50% of your best.
- **Debug builds always use Google's public test ad units.** Real units go in `REAL_*` in `scripts/ads.gd` and are used in release builds only. The app ID in Project Settings → `admob/general/android/app_id` is currently Google's test app ID. Never click your own real ads.
- Desktop/editor runs use the plugin's mock ads: a fake full-screen ad, with the reward after 8 s. Add `-- --no-ads` to play without ads.

```powershell
& "D:\Tools\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe" --headless --path D:\metaflow\runningGm res://tests/ad_policy_test.tscn
```

## Android build

The `Android` preset in `export_presets.cfg` uses a Gradle build (required by the plugin). It builds for arm64-v8a and armeabi-v7a, plus x86_64 for the emulator. Drop x86_64 for store builds.

```powershell
& "D:\Tools\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe" --headless --path D:\metaflow\runningGm --install-android-build-template --export-debug "Android" export/near-miss-debug.apk
```

`package/unique_name` is the placeholder `com.nearmiss.prototype`. Pick your real package name before the first Play upload, because it can never change afterwards.

## Day 2 go/no-go result: GO (stay on Godot)

Tested 26 Nov 2026 on the Android emulator (API 36, Google Play image), debug APK, Google test ad units:

- The UMP consent check ran (debug EEA geography, status REQUIRED). AdMob then initialized, and **a test interstitial and a test rewarded ad both loaded from Google's servers**.
- Windowed emulator run (`-gpu host`), same day: the game renders. **The full ad flow works end to end:**
    1. After 3 finished runs, retrying shows the test interstitial; the next run starts when it closes.
    2. Death → revive offer → REVIVE → Google's test rewarded video → "Reward granted" → close → `rewarded_complete` → `revive`, and the run resumes after a 3-2-1 countdown.
- Google's consent form (EEA debug geography) displays correctly on a later run. Ads initialize after the player answers, and if the form times out the code starts ads anyway.
- Debug-only test switch: create `user://debug_force_revive` to get the revive offer on every death. Command: `adb shell "run-as com.nearmiss.prototype touch files/debug_force_revive"`. Release builds ignore it.
- `adb screencap` returns black frames with `-gpu host`. Use `adb emu screenrecord screenshot <folder>` instead.
- The debug APK is about 243 MB, mostly the unstripped debug engine at ~75 MB per architecture. Release builds and Play's per-device split APKs should be much smaller, but that isn't measured yet.

## Not built yet (by design)

Firebase Analytics (needs your Firebase project's `google-services.json`; `scripts/analytics.gd` keeps the same API), missions, coins/shop, Remove Ads IAP, Daily Run seed, audio, settings screen with the privacy-options (consent) button, release signing.
