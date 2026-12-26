# Cinematic pass: virtual camera + gap rulebook (+ designs for phrases, aerials and effects)

Written for the integration chat. Read `HANDOFF.md` first. This pass adds to the fight flow of pass 3B / 3D; it does not touch the
rhythm layer (`move_kit.gd`, `fight_kit.gd`, judging, scoring).

## Why

`choreo_kit.gd` fills the time between blows with continuous maths (run back, pace, walk in). It has no intent and there is no camera,
so the fight reads as "two sprites moving" instead of a directed fight. This pass adds the two things film language is made of:

1. **A virtual camera**: push in during a wind-up, punch on contact, hold on a hold note, pull back after, a close-up on a taunt.
2. **A gap rulebook**: what a fighter does in the time between two blows is chosen by the LENGTH of the gap (chain, hold ground,
   reset and face off, breather with a taunt), using whatever optional animations the fighter has, instead of pacing for ever.

Both stay what the project already is: **pure functions of (chart, time)**, so the game, the recorder preview and scrubbing agree.
Both can be switched off (`"camera": false`, `"rulebook": false`) and then the old look is exactly restored.

## Rules this pass keeps

- The chart still decides WHEN contact happens. Nothing here moves a contact time or changes judging or scoring.
- `MoveKit` must not call `ChoreoKit` (Godot 3 cannot load two static classes that refer to each other). New dependency chain, one way only:
  `CameraKit -> ChoreoKit, FightKit` and `ChoreoKit -> GapKit`. `GapKit` and `CameraKit` are never called by `MoveKit`/`FightKit`/`GapKit`
  in return.
- New files have their own tunables and their own optional user file, so they do not collide with edits to `choreo_kit.gd`'s tunables.

## New files

| file | what |
|---|---|
| `camera_kit.gd` (`CameraKit`) | `shot_at(...)` the camera for any moment as a plain dictionary; `view(...)` turns it into a centre + zoom inside given bounds. Tunables in `CameraKit.default_tune()`, overridden by optional `user://camera.json`. |
| `gap_kit.gd` (`GapKit`) | `legs(...)` the rulebook: the legs (same shape `ChoreoKit` already uses) that fill one gap between two blows. |
| `tests/t_cinematic.gd` | headless checks (46): legs tile the gap exactly and continuously (3000 random gaps x 2 fighters), no roles a fighter lacks, camera pure / in range / never leaves the bounds, the stage integration, the tunables' clamping. |
| `tests/make_test_fighter.py` | writes two synthetic fighters (`full`: taunt + hop_back + dash_in; `plain`: stance, walk, run only) for the test. |

(`class_name` scripts see each other only after an editor scan: run `--editor --quit` twice.)

## Changes to existing files (small hooks; everything else is untouched)

### `choreo_kit.gd`
- `_legs(t0, c0, t1, c1, loco, tune, ctx = {})`: first line asks the rulebook when it is on and the character has `loco.caps`:
  `if tune.rulebook and loco.has("caps"): return GapKit.legs(t0, c0, t1, c1, loco, tune, ctx)`. `plan_at` passes `ctx = {prev, next}` (the entries around the gap).
- `_at_leg` also returns `u` (0-1 through the leg), `e` (seconds into it), `cam` (the leg's camera hint, or `{}`) and `lift` (px off the ground).
- `motion()` copies `u`, `e`, `cam` into its result and takes `lift = max(attack lift, leg lift)`.
- `_resolve()` knows three new optional roles (`taunt`, `hop_back`, `dash_in`), each with a fallback chain, so nothing breaks when a fighter lacks them.
- `_footwork_leg()`: `taunt` plays in real time from the leg's start, `hop_back` / `dash_in` play ONCE stretched over the leg; the PLAYER
  never taunts (its `taunt` leg shows `neutral`).
- `make_loco()` adds `caps` (which optional roles the fighter has) and the speeds `hop` / `dash`; `default_tune()` gets the rulebook keys (below).

### `mugen_builder.gd` and `mugen_mapper.gd` (so the new roles can be assigned)
- `MOVE_ROLES` and `ALL_ROLES` gain `"taunt"`, `"hop_back"`, `"dash_in"`; `MOVE_SUGGESTIONS` gains `["taunt", 195]` (MUGEN's usual taunt); `hop_back` is
  suggested from action 105 only when `run_back` already took it.
- `MOVE_CHOICES` in the mapper gains three entries. A **sequence** can be assigned to any of them (a "jump_back" sequence makes a fine `hop_back`).
- `character.json` `role_anims` carries the new roles like the other movement roles; `CharacterPack` needs no change (`has_role` / `role_anim` are generic).

### `fight_stage.gd` (the preview, also used by the recorder)
- A `world` child holds every fighter, ghost, shot and effect node; the camera moves `world`. The stage root keeps its "fit into the rect" transform
  and now CLIPS to its 1000 x 520 frame (so a zoom never draws outside the preview).
- `show_time()` computes the shot (`CameraKit.shot_at`) and applies it (`CameraKit.view`) after the fighters are placed.
- `var camera_on = true` (the recorder can bind a key to it).

### `battle.gd` (the real fight)
- A `Camera2D` is added in `_ready` (current, centred). `_process` calls `_update_camera(t, delta)` once per frame: shot -> view -> `Camera2D.position` / `zoom`.
  The HUD, pause menu and results are on their own `CanvasLayer`s, so they are not affected. When the fight has ended the camera returns to the whole frame.
- `hitstop(ms)` also sets `cam_kick` (a hit or a connected parry gives the camera a small extra push and shake that fades in about a third of a second).
  This is the only non-pure part of the camera and it is the fight's alone (the preview does not have it).
- `var cam_tune`, `var camera_on`; F6 toggles the camera while playing (like F5 for the cues).

### `tap_recorder.gd`
- No change needed: it builds a `FightStage`. (The camera follows the preview rect, so the recorder gets it for free.) If the other chat
  merges my earlier recorder UI changes, `camera_on` can get a HUD chip; not required.

## Data / tunables

`user://camera.json` (all optional; a bad value is pulled back into range, like `choreo.json`), see `CameraKit.default_tune()`:
`enabled, max_zoom (1.5), push (0.10), lead (0.12), punch (0.07), punch_decay (0.16), snap (0.02), shake_px (7), shake_hz (34), hold_shake (2.5),
delay_shake (1.5), release (0.5), keep_gap (0.6), tension (0.05), tension_window (1.6), focus_bias (0.25), rise (0.5), focus_ramp (0.06),
taunt_zoom (0.18), hop_pull (0.6), kick_zoom (0.03), kick_px (6)`.

`user://choreo.json` gains: `rulebook (bool, true), gap_chain (0.4), gap_short (0.9), gap_mid (2.2), reset_depth (0.7), face_off (0.18),
taunt_pause (0.25), taunt_every (5.0), hop_lift (0), dash_chance (0.34)`.

## What the rulebook does (by gap length T, from the end of one move to the start of the next)

| gap | name | legs |
|---|---|---|
| T < `gap_chain` (0.4 s) | chain | straight to the next wind-up's start (unchanged behaviour) |
| < `gap_short` (0.9 s) | hold ground | step back a little (never the full retreat), then straight in. No pacing. |
| < `gap_mid` (2.2 s) | reset | back off (`hop_back` if the fighter has it) by an amount that grows with T, stand and face off, walk in (or `dash_in` when time is short) to arrive exactly on time |
| longer | breather | back off, then taunt (if the fighter has `taunt`) and pace in turns until `taunt_every`, face off, approach |

Every choice that has alternatives is made from the chart time (a hash), never from a random number generator at run time, so the same chart
always gets the same staging. Each leg may carry a `cam` hint (taunt: push in on the enemy; hop / dash: follow the travel) that `CameraKit` reads.

## What the camera does

At neutral it is the original static frame (zoom 1, centred), so turning the camera on changes nothing until something happens.

- **Tension**: zoom creeps up slightly in dense passages (`tension`), and relaxes in sparse ones.
- **Wind-up**: eased push toward the enemy (`push`, bias `focus_bias`). A **delayed strike** keeps creeping and trembles (`delay_shake`).
- **Snap + punch**: a tiny pull back in the 80 ms before contact (`snap`), then a punch of zoom (`punch`) that decays in `punch_decay`, and a
  shake along the attack's axis (side: horizontal, up / down: vertical).
- **Hold note**: stays pushed in with a steady low shake for the whole hold (`hold_shake`), then releases.
- **Feint**: half the push, no punch.
- **After a blow**: eases back over `release`, unless the next wind-up is within `dense_gap` (then it stays tight).
- **Leg hints**: taunt = close-up on the enemy; hop back / dash = pull out / lead the travel.
- **Never reveals outside the stage**: the view is clamped to the bounds, so at zoom 1 the camera cannot move at all (shake only shows when zoomed).

## Design notes for the next passes (not built here)

### Phrases (the "director track")
A **phrase** is a run of notes that belong together musically (a verse's riff, a chorus, a fill). The Director would label each phrase once with a
**style** and let the engine stage the notes inside it. Where phrases come from: the chart already has `new combo` flags and timing points (osu!),
long silences (breaks), and note density; a phrase boundary is a new-combo flag or a gap above ~1.5 s. Styles are just bundles of the existing tunables:

| style | meaning | tunables it would set |
|---|---|---|
| Duel (default) | trade blows at close range | the current values |
| Pressure | the enemy never lets go | `dense_gap` up, `stance` up, `retreat_time` down, camera `tension` up |
| Zoning | keeps its distance, shoots / pokes | `stance` negative, `ranged_station` up, camera wide |
| Flurry | very dense: stay in range, no retreats | `dense_gap` very large, `punch` small, `shake` up |
| Finisher | the climax | `push` / `punch` up, slow-mo ideas, letterbox |

Data: a sidecar `direction.json` next to the chart: `{"phrases": [{"from": t, "to": t, "style": "pressure"}], "events": [{"t": 12.3, "type": "taunt"}]}`.
The recorder shows it as a second thin track under the notes. Phrases are optional: with none, every note is "Duel".
The compile step (Director) would turn chart + direction.json + the fighter's capabilities into the shot list; today's `plan_at` + `CameraKit.shot_at` are
its two halves, already pure functions, so that refactor is mostly moving code.

### Aerial attacks from a MUGEN fighter (works today; see the how-to in the chat answer)
Sequence (jump start 40 + rise 41 + the air attack 6xx + landing 47) mapped as an attack, with `air {peak, land}`; `ChoreoKit.lift` does the rest.

### Effects from a MUGEN fighter (not built: design)
MUGEN effects (sparks, dust, auras, flashes) come from state controllers (`Explod`, `Helper`) the importer does not read, so they cannot be taken
automatically. They can be MAPPED: pick an action, say when and where it plays.
`mapping.json`: `effects {name: {action, from, to, anchor ("enemy_feet" | "enemy_muzzle" | "contact" | "player_block" | "player_feet"), offset [x, y], trigger ("windup" | "contact" | "parry" | "hit" | "dodge" | "land" | "taunt"), blend ("normal" | "add"), scale?}}`.
`character.json`: `effects` next to `projectiles`, reusing the projectile parts' frame ids / canvas / anchor. Runtime: `BattleProjectiles._add_effect(...)` already plays a one-shot
animation at a position and time, so effects reuse it; the preview stage needs the same. Until then a RANGED attack's projectile `spawn` and `impact` parts can carry a flash / spark.

## Attack setup fixes (second pass): the leap view, a leap tied to the frames, the landing, strike frames

Why: setting an aerial attack meant guessing pixel heights, the rise followed the wind-up's TIME rather than the jump animation's frames, the landing
frames played in mid-air, and an action with no attack boxes (a projectile throw) could not be an attack at all.

### Data (all optional; an old mapping / character.json behaves exactly as before)
- `mapping.json` attack: `"air": {"peak", "land"}` (existing) plus `"takeoff"` (startup frame where the feet leave the ground), `"apex"` (startup frame where it is
  highest) and `"descend": true`; and `"strike": [first, last]` (inclusive frame numbers of the action / sequence that count as the strike).
- `character.json` move: `air` copies `peak` / `land` (scaled) and `takeoff` / `apex` (frame numbers, not scaled) / `descend`. `strike` only changes how the
  builder splits startup / contact / recovery, so the built move has no new key for it.
- With `takeoff` or `apex` present the height follows the startup FRAMES (`ChoreoKit.air_height_at_frame`): 0 until `takeoff`, an ease-out rise to `peak` at
  `apex` (default: the anticipation frame, the one a delayed strike holds on, so it hovers at the top), then a fall to `land` at the strike. Without them the
  original time curve is used unchanged.
- `descend`: after the strike the height goes `land` -> 0 across the RECOVERY frames (`ChoreoKit.air_descent`); the old drop after the move is then skipped.

### Code
- `choreo_kit.gd`: `air_uses_frames`, `air_height_at_frame`, `air_height_q`, `air_descent` (public, pure, shared with the leap view); `_air_wind_height`
  and `_air_strike_height` used by `lift()` and `ghost_dy()`. ChoreoKit now also calls `MoveKit.startup_at` / `MoveKit._total` (MoveKit still never calls ChoreoKit).
- `mugen_builder.gd`: `set_attack_air(m, aid, peak, land, takeoff = -1, apex = -1, descend = false)`, `set_attack_strike`, `clear_attack_strike`,
  `strike_frames_of(src, a, e = null)`; `attack_parts`, `default_fire_frame`, `default_anticipation` take an optional entry `e`; validation (takeoff / apex /
  strike ranges, "no attack boxes" now says "mark its strike frames yourself"), warnings and the build use it.
- `leap_view.gd` (new Control): the filmstrip, ruler, reference mannequin, peak / strike / own-jump / top-of-screen lines, takeoff + highest markers, phase brackets.
- `mugen_mapper.gd`: in the attack panel, "Tie the rise to the animation's frames" (+ takeoff / highest frame spins), "Come down across the landing frames",
  "Reference figure height", the leap view, and "Mark the strike frames myself" (+ from / to). The leap view redraws on every change and follows the scrubber.
  The top of the screen in the view assumes the fight's layout (ground at 78% of 720 px) and the mapping's `scale`.
- `sequence_editor.gd`: one hint string changed.

### The jump view in the big preview (replaces the filmstrip as the main way to check a leap)
The filmstrip (`leap_view.gd`) is hard to read, so the mapper's existing preview now does the job. While an Attack is selected and its peak or strike height is above 0, `mugen_preview.gd` switches to a JUMP VIEW:
the frame on screen is drawn RAISED to the height the game will lift it to, next to a copy of the fighter STANDING on the ground (its idle frame, with a ruler for how tall it stands), with dashed guide lines at the peak,
at the strike and at the fighter's own jump (labelled in px and as "x its height"), a line from the ground to the raised feet, and a height track at the right edge with every frame's number at its height (blue wind-up, red strike, green landing).
Scrubbing or Play moves the frame along the jump, so you watch it rise and land. The preview lowers its own zoom to fit the jump when it must (the slider keeps its value and comes back when the view ends), and a change of peak, strike height,
takeoff or highest frame redraws at once. The filmstrip is still there behind a checkbox ("Also show the frame-by-frame filmstrip"). New: `MugenPreview.set_lift`, `fit_zoom`; `mugen_mapper._update_lift_preview`.

### Tests (all run headless against synthetic data)
- `tests/make_test_source.py` writes a synthetic MUGEN source (idle, hit, jump launch, in the air, an air attack, a landing, a throw with NO attack boxes, a projectile).
- `tests/t_attack_setup.gd` (38 checks): strike ranges, validation, build and reload of an air dive and an air shot, the lift over time (zero until takeoff, only rises
  up to the apex, peak reached, arrival height, descends across the landing and is down at the end, the old curve unchanged), the leap view's heights.
- `tests/t_mapper_ui.gd` (19 checks, 7 of them for the jump view): drives the real `MugenMapper.tscn`: the throw is refused without strike frames, accepted with them, reselecting shows them;
  an air attack's frame-tied leap and descend are stored and removed again; the leap view follows the controls.
- `tests/t_cinematic.gd` still passes (46).

### Not seen on screen
The leap view's drawing runs without errors but I have not seen it; check the sprite sizes against the reference figure and that the labels do not overlap at your window size.

## Phrases (third pass)

A **phrase** is a run of notes that belong together musically (a verse riff, a chorus, a fill). Instead of directing every movement, you give each phrase one
**style** and the choreography and the camera behave differently inside it. Notes in no phrase are a Duel (today's staging), so nothing changes unless a phrase says so.

### Styles (`PhraseKit.STYLES`, a bundle of the existing tunables; extend or change them in `user://phrases.json`)
| style | meaning | choreo overrides | camera overrides |
|---|---|---|---|
| duel | trade blows at close range (default) | none | none |
| pressure | never lets go | `dense_gap` 0.9, `retreat_time` 0.18, `windup_travel` 0.25 (starts closer), `gap_chain` 0.6, `gap_short` 1.3, `gap_mid` 2.8 | `push` 0.14, `tension` 0.08, `keep_gap` 1.0, `release` 0.35 |
| zoning | keeps its distance, takes its time | `dense_gap` 0.3, `retreat_time` 0.45, `windup_travel` 0.55 (starts farther), `gap_short` 0.6, `gap_mid` 1.6, `reset_depth` 1.0 | `push` 0.06, `punch` 0.04, `tension` 0.02, `focus_bias` 0.1 |
| flurry | very dense: never leaves | `dense_gap` 1.4, `retreat_time` 0.12, `windup_travel` 0.2, `gap_chain` 1.0, `gap_short` 1.6, `gap_mid` 3.0 | `push` 0.12, `punch` 0.04, `shake_px` 9, `tension` 0.10, `keep_gap` 1.5, `release` 0.25 |
| finisher | the climax | `dense_gap` 0.7, `windup_travel` 0.3, `retreat_time` 0.25 | `push` 0.18, `punch` 0.12, `shake_px` 11, `punch_decay` 0.22, `release` 0.8, `max_zoom` 1.7 |

Note `windup_travel` is the share of the way covered DURING the wind-up, so a SMALLER value starts the wind-up closer. The overrides were chosen so that nothing pops where one
style hands over to the next (the test below sweeps a chart that changes style at every silence).

### Where phrases come from
- **Detected** (`PhraseKit.detect`): a new phrase at every silence of `phrase_gap` (1.6 s); style from density (>= 3.6 notes/s and 6 notes: flurry; >= 2.2/s and 4 notes: pressure);
  the last phrase of a chart with more than one phrase and >= 6 notes is the finisher. Boundaries sit in the middle of the silences; the phrases cover 0..end with no gaps.
- **Authored**: `<chart>.direction.json` next to the chart (`map.osu` -> `map.direction.json`; the recorder's `user://chart.json` -> `user://chart.direction.json`):
  `{"version": 1, "phrases": [{"from": 0.0, "to": 12.4, "style": "duel"}, ...]}`. A file is cleaned on load (sorted, no overlaps, holes become duels, unknown styles become duels).
- `user://phrases.json`: `enabled` (false = everything is a Duel and direction files are ignored), `phrase_gap`, `pressure_density`, `flurry_density`, `flurry_min_notes`, `pressure_min_notes`,
  `finisher_min_notes`, and `styles` (change a style's keys or add a new style: `{"styles": {"pressure": {"choreo": {"retreat_time": 0.1}}, "mine": {"label": "Mine", "color": "#ffffff", "choreo": {...}, "camera": {...}}}}`).
  **Because detection is on by default, existing charts get styles automatically; `{"enabled": false}` turns that off.**

### How the styles reach the planners
`PhraseKit.tagged(taps, phrases)` returns a copy of the chart whose notes carry a `"style"` (duels carry none; the chart itself is never changed). `MoveKit.prepare` copies the tap, so the
style arrives on every entry. `ChoreoKit._tune(entries, t, cfg, tune)` (first line of `closing`, `_sway`, `offsets`, `motion`, `lift`, `plan_at`, `ghost_dx`) lays the style of the current or next
move over the tunables (`PhraseKit.tune_for`, which remembers the original under `_base`, so a styled tune is never styled twice). `plan_at` takes where the PREVIOUS blow ended from the previous
note's own style. `CameraKit.shot_at` lays each note's camera style over the tunables for that note's part of the shot, and the nearest note's style for the shot as a whole.
`cfg["phrased"]` (worked out once per chart; `FightStage.set_chart` clears it) makes a chart with no styles cost nothing. `cfg["styles"]` carries the (possibly user-changed) table.
Dependencies stay one way: `ChoreoKit`, `CameraKit` -> `PhraseKit`; `PhraseKit` calls neither (so the style overrides are cleaned by the caller with `sanitize`).

### In the recorder (`tap_recorder.gd`, `Timeline.gd`)
- The timeline draws a coloured band under the ruler per phrase with the style's name (nothing written for a Duel), a faint line where a phrase starts, and a coloured line along the bottom of the overview strip.
- Keys: **P** next style for the selected note's phrase (or the playhead's), **Shift+P** detect again, **;** a new phrase starts at the selected note, **'** join the selected note's phrase to the previous one. The first
  edit freezes the detected phrases (they stop following the notes) and from then on they are saved with the chart as `<chart>.direction.json` (the old file is copied to `.bak` once per session).
- The HUD's selected-note panel shows `phrase STYLE (n notes, detected)`; the F1 sheet lists the four keys (the sheet is taller now: its height cap is 700 px and its row spacing 2 px).
- The preview stage gets the tagged chart, so the recorder shows the staging and the camera of each phrase.

### In the fight (`battle.gd`)
After the chart is loaded: `phrases = PhraseKit.for_chart(song_file, attacks, pcfg)` (the file next to the .osu, else detected) and `attacks = PhraseKit.tagged(attacks, phrases)`; `cfg["styles"] = pcfg.styles`.

### Tests
`tests/t_phrases.gd` (64 checks): config parsing and merging; detection (silences, density styles, finisher, coverage); tagging leaves the chart untouched; the edit operations keep the phrases a clean cover; the direction file
(round trip, messy input cleaned, disabled); style overlay (no copy for a duel, no stacking, custom tables, unknown keys ignored); staging in a ~1.1 s gap (Pressure backs off less than a Duel, Zoning further, Flurry never leaves);
closing never jumps where the style changes along a five-style chart; camera styles (Finisher tighter and Zoning wider than a Duel, always within the zoom limits); the recorder: detection follows the notes, P / ; / ' / Shift+P,
freezing, saving and reloading the direction file, the HUD line and the help sheet. All other suites still pass (46 + 38 + 12).

### Not seen on screen
The timeline's phrase band and labels, the HUD line, and whether the taller F1 sheet fits your window. The numbers in the style table are a first guess: tune them by watching a few songs, or override them in `user://phrases.json`.

## Merge with pass 4b (variants, dodge movement, shared options, blank-button fix)

`pass4b_variants_dodge_options.zip` was merged over this work with a 3-way merge (base = the original zip, which is what 4b was built on). Files only 4b touched were taken as they came:
`battle_actors.gd`, `character_pack.gd`, `move_kit.gd`, `MugenMapper.tscn`, `HANDOFF.md` (a section was appended), and its tests. `fight_stage.gd` merged with no conflict. Six conflicts, all in files we both edited:

| file | conflict | resolution |
|---|---|---|
| `choreo_kit.gd` | both add fields to the motion result and to `_at_leg` (mine: `u`, `e`, `cam`, `lift`; theirs: `leg`) | all fields kept |
| `mugen_builder.gd` | both extend the mapping format's comment (mine: `takeoff` / `apex` / `descend` / `strike`; theirs: `channel`, `dodge`) | both documented |
| `mugen_mapper.gd` (UI) | the attack panel gets my leap view and strike controls, and their "while a HOLD note lasts" option at the same spot | both, leap view first |
| `mugen_mapper.gd` (Assign, checks) | their frame RANGE (the chosen frames become a one-clip sequence, so frames are renumbered) and my hand-marked strike frames (numbered on the whole action) | the range first; the marked strike is shifted by the range's start (3-4 on the action becomes 1-2 in a clip starting at frame 2) |
| `mugen_mapper.gd` (Assign, storing) | `set_attack_air` with my extra arguments, and their `set_attack_channel` | both calls |

One bug was found by a new test and fixed: with a range chosen and strike frames outside it, the clip had already been created (and the selection moved to it) before the refusal. The refusal now comes first and leaves nothing behind.

Run here after the merge: every script compiles (42), and `t_cinematic` (46), `t_attack_setup` (38), `t_mapper_ui` (12), `t_phrases` (64) and the new `t_merge` (7: ranges together with strike frames) pass.
NOT run: 4b's own tests and the earlier suite (978 checks). They need `tests/check.gd`, `tests/fixture.gd` and `run_all.sh`, which were not in the zip. Run `tests/run_all.sh` and `tests/run_cinematic.sh` in the real project.

## Instant attacks, hitbox contact and the ghost trail (fifth pass)

### What changed in how a fight plays
- **Attacks are instant.** The enemy no longer winds up or holds a pose. It walks, dashes, paces and taunts, and a move plays its OWN startup frames at their natural speed, ending exactly at contact. A startup longer than
  `instant_max` (0.45 s) is played faster, never held; a very short one gets at least `instant_min` (0.05 s). The chart's `delay` no longer holds the body (it is kept as `delay_chart` and is the ghost's business).
  `cfg.instant` (default true; `INSTANT_ATTACKS` in `battle.gd`) switches it; false restores the telegraphed wind-up, its old ghosts and everything else exactly.
- **The enemy is already in range when its attack starts** (`ChoreoKit._arrival` returns the full closing distance in instant mode: no lunge during a startup that is now a fraction of a second).
- **The ghost trail** (`ghost_kit.gd`) replaces the old wind-up ghosts: copies of the enemy at where it WILL be and in the frame it WILL show, every 0.1 s for 0.8 s ahead, ending on the strike pose at the moment of contact.
  Their strength depends on how far the next attack is: `alpha_min` (0.07) while it is further than `far` (1.6 s), rising to `alpha_max` (0.6) at contact with a curve (`power` 2). The colour blends from a neutral blue to the attack's own colour as it nears.
  It follows everything the enemy does (walking in, a dash, a hop back, a taunt), because each copy asks MoveKit / ChoreoKit what the enemy will be doing then. It never previews the move being played right now, hides while the enemy is hit or broken,
  skips copies standing on the real enemy, and a feint's copy flickers. A DELAYED strike waits as one steady faint ghost on the strike pose (`delay_alpha`) and only brightens in the last `delay_ramp` seconds, so it does not give the beat away.
  `user://ghost.json`: `enabled, horizon, step, alpha_min, alpha_max, far, power, delay_alpha, delay_ramp, neutral, near_entries, min_gap`. It reads from a slice of the chart around now (a long chart costs the same: 0.7 ms per frame measured on 1000 notes).
- **The camera** pushes in over at least `min_push` (0.45 s) before a strike now that the wind-up is short, and uses the chart's delay (not the body's) for its "long wait pays off" punch.

### Contact from hitboxes (the fighters meet)
The built character used to carry no box data, so the distance was a fixed guess (`MELEE_REACH`). Now:
- the builder writes `body_front` (character: px from the feet to the front of the idle hurtbox), `reach` on every melee move (the front of its strike frames' attack box) and `reach` on the player's `strike_*` roles; all in game px (scaled);
  `MugenSource.attack_reach` / `body_front` measure them. Old characters simply lack the keys.
- `MoveKit.contact_close(mv, a, cfg)` gives each melee attack its own closing distance `close` = `home_gap - (shorter of [enemy reach + player body front, player strike reach + enemy body front] - contact_overlap)`: the enemy's blow must reach the player AND the player's counter must reach the enemy.
  `cfg` carries `home_gap`, `p_front`, `e_front`, `p_reach {dir: px}` (set by `battle.gd` and `fight_stage.gd`), `contact_overlap` (8 px). Without the data an attack has no `close` and the fixed `lunge_dist` is used, as before; ranged attacks never use it.
- `ChoreoKit._d(a, cfg)` is that distance wherever the planner needed "how close is contact" (approach, arrival, departure, the strike window).
- Horizontal only: the vertical overlap (an aerial's `land` height against the other fighter's hurtbox) is not checked.

### Files
New: `ghost_kit.gd`, `tests/t_instant.gd`. Changed: `move_kit.gd` (default_cfg, prepare, `contact_close`; the rhythm layer's timing is the only thing it touches), `choreo_kit.gd`, `camera_kit.gd`, `battle.gd`, `battle_actors.gd`, `fight_stage.gd`, `mugen_source.gd`, `mugen_builder.gd`,
`character_pack.gd` (`body_front`, `strike_reach`, `reach` carried through), `tap_recorder.gd` (the "wind-up squeezed" and "delay trimmed" warnings compare with `tele_want`, and the delay one is off in instant mode).

### Tests
`t_instant.gd` (44) and the builder export checks added to `t_attack_setup.gd` (42): timing, contact distance (and the axes really are `home_gap - close` apart at contact), the trail's alpha / colour / ordering / delay behaviour / agreement with planning from the whole chart / speed, and the stage showing it. All other suites still pass.

### Not seen on screen (please check)
How the instant strike reads at your tempo; whether 0.8 s of trail is the right length and the alphas the right strength (all in `user://ghost.json`); that fighters actually touch with your real characters (needs their hitboxes imported: a character built before this change has no `reach`, so rebuild them);
and that the dash-in before an attack looks natural now that nothing lunges during the startup.

## Combo preview, selecting several notes, phrase length (sixth pass)

### Combo preview (mapper: the "Combos" button next to Sequences, and Tools > Combo preview)
Chain moves together and watch how they flow: a run into an up strike into a low into a dash back or a dodge. It is not limited to attacks.
- **Clips**: an attack you mapped (all its frames, its phases and its leap), a movement or pose role you assigned (idle, stance, walk, run, taunt, hop back, dash in, dodge up / side / down, hits, the player's strikes, stagger),
  ANY frames of ANY action or sequence (action number + from / to, or "Take the mapper's" for what the mapper is showing, including its range), or a pause (the idle loop). New clips go after the selected one.
- **Each clip** has a name, from / to frame, speed (x), how long it lasts (0 = its own length; longer: the frames loop or the last is held; shorter: they play faster to fit), how far it moves the fighter (+ forward, - back, in sprite px) and an optional leap (peak and strike height, like an aerial attack; an attack's own takeoff / apex / descend are kept).
  Movement roles are filled in from the fighter's own constants (walk, run, back-run speeds); a dodge always slides AWAY by the mapping's dodge distance (0.4 x its height when unset), hops on a low attack by the set hop height, and in "only move away" mode stays in its stance.
- **The stage** draws the SOURCE art (so it works before anything is built) with the camera following the fighter, ground ticks sliding past, a dashed line where it began, a faint opponent facing it at a distance you set (so you can see whether a strike reaches), an after-image trail, optional hit and hurt boxes,
  and a leap shown as a dashed line to the ground. The line above the strip says which clip / frame / phase it is on, how far it has moved and how high it is.
- **The strip** shows the clips end to end (red attack, blue role, grey frames, dark pause); click or drag to scrub. Play / Pause, Start, Loop, 1x / 0.5x / 0.25x / 2x.
- **Saved** in the mapping: `mapping.json` -> `combos: {name: {"clips": [...], "opponent": px}}` (and `combo_open`); several combos, New and Delete. Clip fields: see the header of `combo_kit.gd`.
- Files: `combo_kit.gd` (pure: `build`, `pose_at`, `lift_at`, `clip_for_attack / role / frames`, `clip_wait`), `combo_preview.gd` (the window), `mugen_mapper.gd` (button, menu entry, `_on_combos`, refresh on `_changed`). It only reads the mapping.
- Not covered: it plays ONE fighter's moves with simple kinematics (no hit reactions of an opponent, no game timing); the real fight is still `Build and preview fight`.

### Selecting several notes in the recorder
- **Drag a box** over empty space in the lanes to select the notes whose heads are inside (Shift or Ctrl while dragging adds to the selection), **Ctrl+click** (or Shift+click) toggles one note, **Ctrl+A** selects all, Esc clears. A plain click on empty space still moves the playhead and clears the selection.
- **Changed**: a left-drag on the lanes used to scrub; now it draws the box. Scrub by dragging the ruler strip, the overview strip, or with the middle mouse button.
- Edits apply to every selected note: direction (arrows, with Shift / Ctrl / Alt as before), kind (1-4), hold on / off (the main note decides), hold length, delay (the main note's next value to all), nudge ( [ ] ), Delete. The right-hand panel summarises the selection (count, times, directions and kinds, phrases touched);
  the move / answer pickers and the note window still act on the main note only.
- `Timeline.gd`: signals `taps_selected(indices, add)`, `tap_toggled(index)`; property `selected_set`. `tap_recorder.gd`: `selected_set`, `_targets()`, `_on_taps_selected`, `_on_tap_toggled`, `_select_all`.

### Phrase length
- **Make notes a phrase**: select them and press `;`: the phrase starts in the silence before the first and ends in the silence after the last (`PhraseKit.isolate`). **'** joins every phrase the selected notes touch; **P** gives all the phrases they touch the next style.
- **Drag an edge**: each phrase boundary has a small grip on the coloured band under the ruler; drag it to move where the phrase starts (the one before ends with it; it cannot cross its neighbours). The chart and the saved `direction.json` follow when the mouse is released.
- `PhraseKit.isolate`, `phrases_of`, `join_touched`, `set_boundary`; `Timeline.gd` signal `phrase_boundary_dragged(index, time, final)`.

### Tests
`t_combo.gd` (51), `t_select.gd` (41); all earlier suites pass (46 + 42 + 19 + 7 + 64 + 44). 4b's own suite (`tests/run_all.sh`, including its layout test that checks buttons are not clipped) was not run here: please run it, since a "Combos" button and a window were added to the mapper.
Not seen on screen: the combo window's layout at your window size, how the box selection and the phrase grips feel.

## Status

### Built and run (headless Godot 3.5.3, against synthetic fighters made by `tests/make_test_fighter.py`)
`tests/t_cinematic.gd`: **46 checks, 0 failed** (and see the second pass below for 38 + 12 more).
- every script touched here compiles (`battle.gd`, `fight_stage.gd`, `choreo_kit.gd`, `mugen_builder.gd`, `mugen_mapper.gd`, the two new ones);
- the rulebook: 3000 random gaps x 2 fighters give legs that start and end exactly on time, have no holes, keep the closing distance continuous and inside 0..max;
  a fighter without `taunt` / `hop_back` / `dash_in` never gets them; the rulebook is deterministic; with `rulebook: false` only the original roles appear;
- planning over a test chart: the closing distance never moves faster than 1.5x the fighter's top speed; taunt and hop back show up in the long gaps; legs carry camera hints;
- the camera: pure (same input, same output), zoom within `1..max_zoom`, no zoom step larger than 0.03 in 1/240 s, the view never leaves the bounds, at rest it is exactly
  the whole centred stage, a punch and shake appear at contact, a kick pushes in, disabled = wide, tunables are clamped / typed / ignore bad JSON;
- `FightStage` integration: it zooms during the chart, the visible window always stays inside the 1000 x 520 frame, `camera_on = false` restores the old picture, fighters live under `world`.
- `cinematic_timeline_test.png` is a plot of one run (distance, roles, zoom, shake) for the test chart.

### NOT run (needs your project and a screen)
- `battle.gd` end to end (it needs your songs, characters and `sfx/*.wav`; it compiles and uses only APIs the stage test exercised). Check: the fight looks the same as before with
  `camera.json` `{"enabled": false}`, and F6 toggles it live.
- Whether the preview's CLIPPING looks right on screen (`VisualServer.canvas_item_set_clip` on the stage's own canvas item, the same call a Control makes for `rect_clip_content`).
  If your Godot build clips wrongly, the fallback is to put the stage in a `Control` with `rect_clip_content = true`, as `fight_preview.gd`'s `area` already is.
- The mapper UI (the three new entries in the Movement list are plain additions to `MOVE_CHOICES`; the builder loops `ALL_ROLES`, so they build like the other movement roles).
- Real MUGEN taunt / hop / dash animations: the stretch of a hop or dash over its leg and the real-time taunt are tested with synthetic frames only.

### Applying it
1. Copy the new files (`camera_kit.gd`, `gap_kit.gd`, `leap_view.gd`, `phrase_kit.gd`) and the changed files (the diff is `cinematic_pass.diff`: about 410 added lines and 46 removed in 6 existing files, both passes, plus 3 new source files). If the other
   chat has changed those five files, apply the diff by hand: every hunk is a self-contained hook.
2. Open the project in the editor once so it registers the two new `class_name`s in `project.godot`.
3. `godot --path <project> -s tests/t_cinematic.gd -- <dir from make_test_fighter.py>`.

## Combos as data, templates and chains (seventh pass)

### Into the fighter data
- Attack clips remember their `move` (the mapped attack's name, which is the built move's name) and `dir`. `ComboTime` (new, `combo_time.gd`, depends on nothing but the imported source) holds the combo timing the preview uses (`build`, `natural_seconds`, `segment_at`) and adds
  `contact_time` (when an attack clip's startup frames have played) and `moves_of(src, clips, hold, names)`. `ComboKit` now delegates its timing to it, so the preview and the builder can never disagree, and the builder does not depend on the preview's code.
- `MugenBuilder.build_combos(src, m)`: for each combo in `mapping.combos`, its attacks and when each lands: `{name: {"moves": [{"move", "dir", "at"}], "span": seconds}}`, `at` = seconds after the FIRST attack lands (the clip timing, including the pauses and runs between, any speed or length change, and a squeeze to fit).
  A clip whose attack is no longer mapped is dropped, and a combo needs two or more attacks to be carried; `notes()` says what was left out and why. `build()` writes `character.json` -> `combos` and reports the count.
- `CharacterPack.combos`, `combo_names()`; moves the character does not have are skipped when it loads (and a combo left with fewer than two is dropped). Run, dash, dodge and other non-attack clips are NOT exported: the enemy's footwork between blows is already staged by the planner.
- The Combos window says whether the combo will be carried ("needs two or more attacks"). **Rebuild a fighter after editing a combo** for the game and the recorder to see it.

### Templates and chains in the tap recorder
- **K** opens a list of the enemy's combos, each offered twice: **Stamp as notes** (a template: ordinary notes at the playhead with the combo's moves, directions and gaps, which you can then select, nudge, change or delete like any others) and **Stamp as a CHAIN**.
- A chain is the same notes plus a shared `"chain"` id (`name#1`, `name#2` ... saved in the chart file; the loader and `MoveKit.prepare` keep it). **Y** chains the selected notes (two or more), **Shift+Y** unchains them: so any notes can be a chain, not only stamped combos.
- **What a chain does** (`ChoreoKit._chained`, `_stays`): between two notes of the same chain the enemy stays at striking range however far apart they are, instead of backing off and coming in again. The four places that used the gap rule (`dense_gap`) all use `_stays` now: the approach, the retreat, the leap's drop and the previous blow's departure. With a chain stamped from a combo, the moves and timing are exactly those previewed.
- The timeline draws a cyan bracket under a chain's notes; the right-hand panel says "chain NAME (note 2 of 3)" for a single note and counts chained notes in a selection; the F1 sheet lists K, Y and Shift+Y and now scrolls (it had outgrown a small window).
- Not included: saving selected notes AS a new combo from the recorder (combos are authored in the mapper), and nothing yet plays a chain's notes differently in the ghost trail or camera (they work from the notes as usual).

### Tests
`t_chain.gd` (39): the contact times (including after a squeeze, and with a removed attack), what the builder writes and the pack reads (and drops), the planner (a 4 s gap: the enemy keeps 300 of 300 inside a chain, backs off without one, two different chains are not one), the recorder (stamp as notes, as a chain, ids, saving and loading the chart, Y / Shift+Y, the panel, the menu with and without combos, the scrolling help sheet).
All other suites pass: 46 + 42 + 19 + 7 + 64 + 44 + 41 + 51. 4b's own suite still has to be run in the real project.

Merged later into the newer build: the recorder key is J (K is the movement panel).
