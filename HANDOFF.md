# Rhythm fighter: handoff

Read this first when picking the project up in a new chat. Keep it up to date: change it in the same pass as the code.

## What it is
A rhythm game in **Godot 3.6.2 (GDScript 3, not Godot 4)**: songs (osu charts) drive an enemy's attacks; you parry
(up / down / side) or dodge on the beat. Fighters come from MUGEN characters, imported and mapped inside the game.

## Working rules
- GDScript 3, tabs. `class_name` scripts see each other only after an editor scan (run `--editor --quit` twice).
- `./tests/run_all.sh` (see tests/README.md) must stay green. 978 checks at the time of writing (all run against the real project, including pass 3's menu checks).
- The author's `project.godot` was never seen, so stretch / input settings are unknown. Real MUGEN characters, real audio
  and anything visual were never tested by the assistant: only headless logic.
- One pass = one zip of changed files + updated docs. Do not leave work half in two places.
- File ownership when two chats work at once: the IMPORTER chat owns `mugen_importer.gd`, `mugen_sff.gd`, `mugen_air.gd` (and
  `mugen_text.gd` if it adds one). Everything else is the integration chat's. The one thing the integration chat needs from the
  importer is its hook (see "Importer contract").

## Files
Runtime (the fight)
- `battle.gd` the fight scene's script (clock, chart, results). Helpers: `battle_actors.gd` (rendering the two fighters,
  lunges, ghosts, the player's animations), `battle_judge.gd` (input, parry / dodge / hold judgement, rhythm, score),
  `battle_projectiles.gd` (bullets, beams, sparks), `battle_pause.gd` (Esc pause menu with a 3-2-1 resume).
- `move_kit.gd` lays a chart out into timed moves; `fight_kit.gd` pure timing helpers shared by the fight and the preview.
- `character_pack.gd` loads a built fighter (character.json) and answers questions about it (frames, roles, animations,
  moves, projectiles). `fight_stage.gd` draws the fight at any moment (recorder preview, autoplay); `fight_preview.gd` wraps it
  in a window for the mapper.
- `choreo_kit.gd` WHERE the two fighters stand at any moment (stance, approach, retreat, sway, the player's steps) and the hitstop
  rule: a pure function of (chart, time) like `move_kit.gd`, used by the fight and the preview. Tunables: `ChoreoKit.default_tune()`,
  overridden by an optional `user://choreo.json` (see the file's header).
- `sequence_editor.gd` the mapper's Sequences window (a sequence = an action made of clips of other actions; the recipe is mapping.json's
  `sequences`, compiled by `MugenSource.apply_sequences` into an in-memory ACTION with id 90001 and up, so attacks, poses and movement
  roles take it like any action; fighter.json is never touched, so re-importing keeps the recipes).
- `afterimage.gd` faded copies behind a fast-moving fighter (a pool of Sprites; `follow()` each frame; tunables `trail*` in ChoreoKit).
- `hit_meter.gd`, `rhythm_meter.gd` HUD (Node2D, fixed pixel sizes); `audio_cues.gd` cue track; `calibration.gd` audio offset.
Menu and tools
- `menu.gd` select screen, `song_library.gd` lists songs and fighters, `game_settings.gd` user://settings.cfg (offset, cues,
  picks: "enemy", "player", "song"), `chart_loader.gd` osu / json charts, `tap_recorder.gd` chart editor with live preview (its NOTE WINDOW, `recorder_inspector.gd`, [I]: kind / delay / hold / the enemy's
  attack / the player's answer as lists, and `variety_kit.gd`'s whole-chart tools: cycle or shuffle attacks and answers, clear, one-step undo;
  M / N still cycle and now say why they did nothing),
  `Timeline.gd` its timeline control.
MUGEN import and mapping
- `mugen_text.gd` reads MUGEN's text files from raw bytes (UTF-8 / UTF-16 / Latin-1 / Shift-JIS safe); `mugen_sff.gd`, `mugen_air.gd` read
  sprites (SFF v1 PCX; v2 raw / RLE8 / LZ5 / PNG) and animations; `mugen_importer.gd` imports a .def into fighter.json, falls back
  to the only .sff / .air next to it when the .def names none, and keeps a frame whose sprite cannot be had as `"sprite": null`;
  `mugen_hints.gd` (separate on purpose) reads the .def's size and the state files for projectile hints, as bytes decoded as
  UTF-8 / UTF-16 / Latin-1, and writes hints.json; `mugen_source.gd` the imported fighter as data (+ hints, blank frames, the
  import report, projectile heuristics);
  `mugen_builder.gd` turns a mapping into a built fighter and verifies it; `mugen_mapper.gd` + `mugen_preview.gd` the mapping UI.
- `Main.gd` is an OLD copy of battle.gd. `Main.tscn` may still point at it: it must point at `res://battle.gd`.

## Data formats
**mapping.json (v2)** (the mapper's work; old v1 files are upgraded on load, so back them up):
`version, name, use ("enemy"|"player"|"both"), scale (0.05-16, whole numbers stay pixel-crisp), filter ("auto"|"nearest"|
"smooth"), hold_seconds, speed, speeds {action: x}, roles {role: {action, from, to (-1 = last), end, speed?, contact? [a,b]}},
attacks [{action, dir, anticipation, name, style?, projectile?, fire_frame?, muzzle? [x,y]}] (names are unique; the FIRST attack
of a direction in this list is that direction's default), variants {slot: [{name, action, from, to, end, contact?}]} (extra
animations of a hit / strike / dodge slot; roles[slot] is the default), projectiles {name: {kind, fly, spawn?, impact?}}`. Roles: idle, stagger, hit_/strike_/dodge_ up|side|down, and the optional movement roles neutral, walk_fwd, walk_back, run, run_back
(loops: how a fighter looks while it moves about between blows; `MOVE_ROLES` in `mugen_builder.gd`). The header of `mugen_builder.gd` documents it.

**character.json (v2)** (what the game loads): `format "rhythm-character", version 2, name, style, facing, roles (a LIST
["enemy","player"]: menus read it), frames {id: file}, canvas, anchor, height, portrait, idle, stagger, moves {id: {startup,
contact, recovery, channel, ghost, style, fire_frame?, fire_time?, projectile?, muzzle?}} (keyed by the attack's name), move_order
{"up": [ids], "down": [...], "side": [...]} (default first), role_variants {slot: [{name, anim}]}, animations {id: {frames [{f,d}], loop,
loop_start, phases?}}, role_anims {role: animation id}, projectiles {name: {kind, fly, spawn?, impact?, anchor, canvas}}`, plus
the older pose / rec_ keys. Frame ids are `<action>_<index>`; projectile frames `p_<name>_<action>_<index>` on their own canvas.

**hints.json** next to fighter.json (optional): `size {localcoord, xscale, yscale}`, `projectiles`, `helpers` from the state files.
**Sequences and leaps** (mapping.json): `sequences {name: {id (90001+), steps [{action, from, to (-1 = last), speed}], elastic (step index or -1)}}`;
an attack may carry `air {peak, land}` (px before scaling): the enemy rises to `peak` during the wind-up, is `land` px up at the strike and comes
down after it (`ChoreoKit.lift`, a function of time like everything there; character.json moves[id].air is already scaled). The elastic step's last
frame is the default anticipation frame (the wind-up holds there when there is spare time). Frames of a sequence are copies, so sprites, offsets
and Clsn boxes come along; a frame that would hold forever inside a sequence is given 10 ticks.
**Chart note**: `{t, dir ("up"|"down"|"side"), kind ("either"|"parry"|"dodge"), fake, delay, hold, move?, response?, variant?}`.
`move` names the enemy's attack; `response` names the player's answer variant; `variant` is a number (0 default, 1 the second
move of that direction / the first extra response) used when no name is given. osu! charts set `variant` from the hit object's
SAMPLE SET (normal / nothing = 0, soft = 1, drum = 2): the hit-sound bits already mean feint / dodge / parry in the "hitsound"
kind mode. The recorder: [M] cycles the selected note's move, [N] its response.

## Decisions already made (keep them)
- Fight flow (pass 3B): the rhythm layer (when contact happens, the lane, the telegraph) is untouched; `choreo_kit.gd` only decides
  spacing. The closing distance D (`cfg.lunge_dist`, home gap minus MELEE_REACH) is shared between the fighters (`player_share`);
  the player's steps are cosmetic and planned from the chart. The approach is by TIME across the wind-up (not by frame number);
  after a blow they back off to a stance, unless the next wind-up is within `dense_gap`. `"enabled": false` restores the old lunge.
  Shots leave from `host.enemy_stand` (where the enemy stands now), not `enemy_home`. Hitstop is visual only (`host.hitstop(ms)`;
  both fighters' pictures freeze, the song, judging and shots go on). `MoveKit` must not call `ChoreoKit` (Godot 3 cannot load
  two static classes that refer to each other): `ghost_specs` returns the ghost's moment ("t", "i") and `ChoreoKit.ghost_dx` places it.
- `role_anims` holds the role -> animation table, because `roles` must stay the legacy list the menus read.
- A one-frame pose has NO animation entry: the old pose + recovery frames are used for it. Multi-frame roles are animations;
  hit / strike / dodge animations carry `phases` (startup / contact / recovery counts) and a player animation starts at its
  first contact frame (the player has no lead time).
- Scale comes from the .def (localcoord, xscale) for new fighters; fighters are NOT forced to one height. "Fit to height" is
  optional. An existing mapping keeps its scale.
- Sequences (planned) are visual only for now, as a list of typed steps the runtime skips if it does not know the type, so
  fight-changing steps can be added later. No GDScript from downloaded character packs (it would run with full access).
- Variants (done): an attack direction or a player response slot holds an ordered list; the FIRST assigned is the default; a
  note can name another or ask by number; an unknown name or number falls back to the default. MoveKit.move_for no longer
  rotates through a direction's moves, so a chart with no names always gets the first move of each direction.
- At runtime a response variant is the pose string `strike_up@kick` (CharacterPack.resolve_pose(pose, note)); the judge and the
  preview stage resolve it from the note being answered. Whiffs have no note and use the default.
- A blank frame (`"sprite": null`, a sprite that is not listed, or whose image cannot be loaded) shows nothing but works; a frame
  time of 0 is shown for one tick. The builder never fails because of one, but a role whose frames are ALL blank is a problem.
- Hint scanning is separate from importing, and reads files as bytes (File.get_as_text() returns "" for non-UTF-8 text).

## Importer contract (what the rest of the project relies on)
The importer may be rewritten freely if it keeps: `MugenImporter.import_def(def_path, root)` and `import_files(air, sff, out_root,
display_name)` returning a dictionary with at least `ok`, `problems`, `json` (path of fighter.json), `dir`; fighter.json in the
documented shape (`"sprite": null` for a frame that has no sprite); optional `import_report` (any dictionary: shown as text in
the mapper's "Import report...") and `warnings` (a list); and, after a successful import, the one hook line in `import_def`:
`MugenHints.scan_and_write(def_path, res["dir"])` (if it is missing the mapper's "Scan .def" button still does the job).
The importer does not decide the size of fighters (the .def's scale is applied by the mapper / builder) and does not read .cns.

## Variants, dodges and shared options (pass 4B)
- **Variants are automatic** (`MugenBuilder.assign_animation`): the first animation given to a slot is its default; a different one given to the same
  slot is added as a variant (typed name, else v2, v3 ...); the same one again only updates it. `remove_animation` removes one; removing the default
  promotes the first variant. `VARIANT_SLOTS` = hit_/strike_/dodge_ up|side|down + neutral, walk_fwd, walk_back, run, run_back. idle and stagger keep
  ONE animation (a new one replaces it). The mapper has no "add as variant" checkbox any more; its list ("This slot's animations") works for poses and
  movement. Movement variants rotate from one leg of walking to the next (`ChoreoKit._with_variant`, `motion.leg`).
- **Dodges always move the player away** (`ChoreoKit.dodge_motion`, `CharacterPack.dodge_settings`, mapping `dodge {mode, distance, hop}`, set in the
  mapper's fighter settings): "move_anim" also plays the dodge animation, "move" only slides back in the stance. With no dodge animation for the
  lane (or move only) the move is x1.6 and a LOW attack gets a small hop. Used by `battle_actors.gd` and `fight_stage.gd`.
- **Options for every kind**: the range of frames now works for attacks too (the range is kept as a one-clip sequence `clip_<action>_<from>_<to>`);
  "when the animation ends" (hold / loop) shows for poses, stagger and movement; an attack has "during a HOLD note: hold the last strike frame /
  loop" (`channel` -> `moves[id].channel_mode`; melee defaults to hold, ranged to loop; old characters still loop).
- Fixed: removing a sequence step while it was playing threw an index error (`sequences_changed` now clamps the preview). Fixed: the Assign and
  Remove buttons were blank (code-made buttons were set to clip their text; they no longer are).
- From the author's todo.gd, NOT done yet: burst rules (only the last parry of a burst shows the damage), ghost-trail preview mode, no-windup rule,
  combos preview, counter-attack parry, clash of the counter and the strike, A-to-B animation preview, bridges and crossfades, contact from hitboxes.

## Mapper layout (pass 4A)
`MugenMapper.tscn` now holds the real layout as nodes (open it in the editor and move things): `Margin/Main` = `TopBar` (File / Suggest / Tools menus,
a Sequences button, the title), `Body` (HSplitContainer: `LeftPane` = filter + `ActionList`, then `RightSplit` HSplitContainer: `CentrePane` = `Preview`
(with `Overlay`), `PlayRow`, `ZoomRow`, and `RightPane` ScrollContainer > `RightPanel` = `ActionInfo`, `RoleSection`, `FighterSection`, `BuildSection`,
`ChecklistSection`), `StatusLabel`. The script binds those nodes and fills the sections with controls; buttons / labels it makes clip or wrap, so
nothing widens a panel. The old problem was the top row of seven long buttons: it made the whole window's minimum width larger than the screen, pushing
the right panel off. `mugen_mapper.gd` made on its own (the other tests do this) adopts the layout from the scene. `tests/t_mapper_layout.gd` checks
four window sizes (1920x1080 down to 820x520). The author had commented out four top buttons and set the centre to SIZE_FILL as a workaround; both are gone.

## Real-fighter test and movement data (pass 3C)
The assistant ran the importer, the suggestions, the builder and the preview stage on a REAL fighter (kfm720.zip, MUGEN's Kung Fu Man 720p):
117 actions / 240 sprites import in ~9 s, 37 attacks map, the build takes ~3 s and plays through `fight_stage.gd`. Findings: the standard
numbering holds (0 stand, 20/21 walk, 100 run, 105 hop back, 40/41-43/47 jump, 600+ air attacks); the walk and jump STATE logic lives in
`common1.cns` (not in the fighter's folder), but the fighter's .cns has `[Velocity]` / `[Movement]` / `[Size]`. `MugenHints.read_motion` now reads them
into hints.json `motion`; `MugenSource.motion()` / `jump_stats()` (peak = v^2 / 2a: KFM jumps ~321 px in 38 ticks); the builder writes
character.json `footwork {walk_fwd, walk_back, run, run_back}` (game px per second = speed x 60 x scale) and `CharacterPack.footwork_speed(role)`;
`ChoreoKit.footwork` paces the cycle by it (tunables `authored_stride`, `stride_scale`). `MugenBuilder.suggest_movement` (roles from the usual
numbers) and `suggest_sequences` (jump / jump_fwd / jump_back and air_<id> for each air attack) back the mapper's "Suggest movement + jumps" button;
the attack panel shows the fighter's own jump height. KFM's real walk speed is 288 px/s at scale 0.5 and one cycle covers ~230 px (1.2 heights): the
old planner's motions (a ~60 px closing, a 14 px sway) were far smaller, so the legs barely moved: hence LOCOMOTION (next section).
Seven KFM attacks warn "no startup frames" (their first frame already has an attack box): not handled yet.

## Locomotion (pass 3D)
`ChoreoKit.plan_at(entries, t, cfg, tune)` plans the closing distance from the chart when `cfg.loco` exists (`ChoreoKit.make_loco(pack, tune)`: the
character's real walk / run speeds from the .cns, else 1.5 / 3 heights a second) and the character has a melee move. Between two blows: run back
(after a blow), pace back and forth (walking, standing `pace_pause` at each end, `pace_speed` x the walk speed) while there is time, then walk in so as
to ARRIVE at the next wind-up's start position (`windup_travel` of the way before striking range) exactly when it begins; a gap too short for that goes
straight there; blows closer than `dense_gap` keep striking range. Each leg has one role (walk_fwd / walk_back / run / run_back / neutral) and its
cycle is counted from the leg's start (`ChoreoKit.footwork` uses `motion.role` and `motion.d`), so a walk starts on its first frame and the roles do not
flicker; a missing walk_back plays walk_fwd backwards from its last frame. `spread` pushes the two homes apart (battle.gd and fight_stage.gd), because
a real walk cycle (KFM: ~230 px) needs room. `"locomotion": false` (or a cfg without `loco`, or a character that never closes in) gives the old
glide-and-sway. On KFM over 40 s the enemy walked ~5400 px (before: ~60) and stood still ~20% of the time (the pauses). Not built: the legs of the
two fighters are planned from ONE closing distance (the player moves `player_share` of it), so the player's steps are slower than the enemy's.

## Fight flow, what is built and what is next (pass 3B)
Built: the planner (fighters glide in during the wind-up, back off after a blow, sway between exchanges, stay close in dense
passages, the player steps in, a short hitstop on a connecting parry) AND the movement roles: the mapper's "Movement" part assigns
neutral / walk forward / walk back / run forward / run or dash back; `ChoreoKit.footwork` picks the animation from the frame's `motion`
(closing speed; a retreat after a blow is a run when its peak speed reaches `run_speed`) and drives the cycle by DISTANCE covered
(one stride = `stride` x the fighter's height), so the feet do not slide. Fallbacks: walk back plays the forward walk in reverse,
run uses the walk, no walk slides the idle (the builder says so in its notes). `CharacterPack.height` now reads the built height. Measured headlessly: the share of time the
enemy is idle AND nobody is moving fell from 47% to 4% on a blow every 2.3 s (`t_choreo.gd`). Recorder (done): the note window and variety tools above. Names ON the timeline notes are not done: `Timeline.gd` was not in the zip
the assistant saw. Afterimages (done): a trail behind a fighter moving faster than `trail_speed`. The "reaction chain" (recoil, recover, next
lead-in) is the planner + hitstop + the run-back retreat + this trail: no separate per-note data. Sequences (done): the Sequences window, `air` leaps for enemy attacks. Not built yet, in this order: (reaction chains: see above)
(recoil, recover, next lead-in, recovery skipped on tight beats), a tunables panel (today: edit user://choreo.json), a preview of a sequence stretched to different beat gaps in the Sequences window, leaps for the player's answers, per-step hold lengths, per-move reach from the Clsn1 / Clsn2 boxes, flavor events on the timeline. Unverified: how it LOOKS (tune by editing
user://choreo.json, e.g. {"drift_amp": 8, "stance": 0.3, "approach_power": 2.2, "walk_speed": 30, "stride": 0.8}) and the new mapper
controls on screen (only driven headlessly).

## Remaining work, in order
1. (done in pass 2: named moves, the note fields, M / N in the recorder, osu! sample sets, response variants, blank frames,
   import report.)
2. Pass 3, HUD as Controls on a CanvasLayer anchored to the screen, menu and calibration at several window sizes, then the
   scoring screen (grade, counts, combo, early/late histogram, per-direction accuracy, saved bests in user://, retry / menu).
   The current results screen is a dim ColorRect and one Label sized once from the window.
3. Pass 4, sequences: data in both the mapper and character.json, chart events (a sidecar file next to the .osu), a recorder UI to
   place them, rule: they play over the enemy's idle and an attack cuts them short.
4. Pass 5, a settings screen (volume, UI scale, key rebinding) and a responsive mapper layout (split containers).
5. Smaller ideas: per-fighter hit sparks from MUGEN effect actions, difficulty presets.

## Known gaps
- Pass 3 (HUD, scoring screen, saved bests) and pass 3B (fight flow, recorder, sequences) were merged by hand: `battle.gd` and `battle_judge.gd` carry both
  sets of hooks (hitstop / trails / motion from 3B; score / HUD / results from 3). With the full project (Rhythm_Game_Proto zip) every check was run, including the 10 menu-layout checks.
  Note: `godot --editor --quit` hangs on this project in the assistant's sandbox; the tests run fine without it because project.godot already lists the classes.
- Not tested with real MUGEN characters or real audio. A `.def` with missing or odd values may need a manual scale.
- The mapper's green spawn marker drawing could not be checked headlessly.
- The project in the zip the assistant saw had no `project.godot`; `.git` held a ~3 MB blob (see PASS1_NOTES.md).

## Pass 3 (HUD, scoring) - added by the integration chat
New files: `battle_score.gd` (BattleScore: grades, combo, points, timing, accuracy, score book in user://scores.json),
`battle_hud.gd` (the HUD on a CanvasLayer with anchored slots for the two meters, score and combo labels, and the battle's
message label), `battle_results.gd` (the results screen). Hooks: `battle.gd` (score, hud, `_show_results` calls BattleResults),
`battle_judge.gd` (five calls into `host.score`), `calibration.gd` (label under an anchored Control root). Test: `tests/t_pass3.gd`
(115 checks: the score logic, the book, a whole fight feeding the score, layouts at five window sizes).
Rules learned: anchors only work under a Control parent (a Control under a Node2D sees a 0 x 0 parent area); to test a layout
at a given window size, put the scene in a `Viewport` of that size (resizing the root viewport does nothing in headless runs).
Score: PERFECT within 35 % of the window (300 pts), otherwise GOOD (100), a completed hold +200, multiplier 1 + 0.02 x combo
(cap x2); accuracy = (perfect + 0.7 x good) / judged notes; feints fallen for break the combo but are not judged notes.

## Cinematic pass (camera, gap rulebook, leaps, strike frames, phrases)

Full notes: `CINEMATIC_PASS_NOTES.md`. In short:
- `camera_kit.gd`: a virtual camera as a pure function of (chart, time); `battle.gd` drives a `Camera2D` with it (F6 toggles), `fight_stage.gd` moves a `world` node and clips to its frame.
- `gap_kit.gd`: what the fighters do between blows, chosen by the length of the gap (new optional movement roles `taunt`, `hop_back`, `dash_in`).
- `leap_view.gd` + the mapper's attack panel: leaps tied to the animation's frames (`air.takeoff`, `air.apex`), `air.descend`, and `strike: [first, last]` for an action with no attack boxes.
- `phrase_kit.gd`: phrases with a style (duel, pressure, zoning, flurry, finisher), detected or authored (`<chart>.direction.json`, recorder keys P ; \' Shift+P); the style reaches `ChoreoKit` and `CameraKit` through a `"style"` on each note.
- Dependencies stay one way: `ChoreoKit` and `CameraKit` call `GapKit` / `PhraseKit`; those call neither of them back, and `MoveKit` calls none of them.
- Tests: `tests/run_cinematic.sh`.
- **Instant attacks, hitbox contact, ghost trail** (see `CINEMATIC_PASS_NOTES.md`, "Instant attacks"): `cfg.instant` (default true; `INSTANT_ATTACKS` in `battle.gd`) makes a move play its own startup frames at natural speed ending at contact (no stretched wind-up, no held pose, a chart delay never holds the body);
  `ghost_kit.gd` draws a trail of copies of the enemy running ahead along its planned path (faint far from an attack, clearer as it nears); the builder now writes `body_front` (character) and `reach` (move, and the player's strike poses) from the hitboxes, and `MoveKit.contact_close` gives each melee attack its own `close` distance.
- **Combo preview** (mapper, "Combos" button / Tools menu): `combo_kit.gd` (pure) + `combo_preview.gd` (window). A combo is a list of clips (a mapped attack, an assigned movement / pose role, any frames of any action, or a pause) played end to end with the imported art, each with its own speed, length, distance moved and optional leap; saved in `mapping.json` under `combos`.
- **Recorder selection**: drag a box over notes to select several (Shift / Ctrl adds, Ctrl+click toggles, Ctrl+A all); kind, direction, hold, delay, nudge and delete apply to all of them. Phrase length: select notes and press `;` to make them a phrase, or drag a phrase's edge on its coloured band. NOTE: a plain left-drag on the lanes no longer scrubs (it draws the selection box); scrub by dragging the ruler strip, the overview strip, or with the middle mouse button.


## Assist levels, settings, counter attacks
`settings_dialog.gd` / `SettingsDialog.tscn`; `glint.gd` (ring off); `TimingRing.approach_alpha`; `BattleScore.assist_bonus`; `AudioCues` reads `cfg.count_in` / `cfg.beat_sounds`.
Counters: `CharacterPack.counter_move` + `BattleActors.play_attack / hold_attack` (pose "atk:<move id>"). Recorder fighters: GameSettings picks `rec_enemy` / `rec_player`.
`calibration.gd` was missing from the zip this pass was made from.
