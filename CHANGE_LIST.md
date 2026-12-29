# Rhythm game: change list

Godot 3 project. When starting a new chat, upload your **current** project (with the earlier updates applied) and this file.

## Decided, still to build (suggested order)
3. **Movement, stage 2:** jumping past each other to swap sides (mirror the whole fight scene, steady camera, only with time to land), and both Left and Right deflecting side attacks. Stage 1 (move pool, two-fighter moves, per-song settings; `move_director.gd`) is built and needs tuning by eye.
4. (built, see "Assist and settings") Timing ring assist levels.
5. **Live projectile preview** beside the piece options, looping against a copy of the fighter, updating as values change.
6. **Tap recorder and preview fight behave like the game** (hit reactions, pushback, ring).

## Still wanted, lower priority
- The same options on every animation slot: variants (idle and defeated still lack them), manual loop points, jump settings.
- A "parry only" option for maps.

## Set aside
- Rising when hit (skip if too complex).
- A minimum gap between chart notes (suggested, not decided).

## Already built
Variants for taunt, hop back and dash in; projectile delete button; projectile pieces and presets; pushback; skipping hit animations in quick runs; timing ring and cleaner count-in ticks; preview window fix; results screen fix; mapper option "Use directional attacks as parries"; counter-attacks (perfect parry of a phrase's first note, within 40 ms; hits only on counters or with 1 s of room; clash otherwise). These two are untested by feel.

## Merged from the other chat (pass 6)
Combo preview in the mapper, selecting several notes and dragging phrase edges in the tap recorder. See CINEMATIC_PASS_NOTES.md.

## Worth knowing
- Nothing has been tested with your real MUGEN fighters; tests used placeholder art.
- Battle.tscn asks for Battle.gd but the file is battle.gd. Rename one to match before exporting.

## Added: title screen and song flow
Title > Fight / Mapper / Tap Recorder. Each song has its own songs/<name>/ folder (audio, map.osu, chart.json, *.chart.json, song.json for finished marks). Not yet checked by eye.

## Assist and settings (untested by eye)
Settings window (title and select screens): ring full / fades before the hit / fades with a streak / off with a glint; cue sounds, counting ticks, hit sounds, volume.
Score bonus: fading x1.15, off x1.3, no counting ticks x1.1. Counters play the player's attacks (in turn; a note's "response" can name one).
Mapper: "Also use this attack as a parry". Song picker: enemy and player for the tap recorder.
The full ring and the glint both follow the real contact time, so they still give away delayed strikes.

## Merge with combos, indicators, dodge chase, sprite height (untested by eye)
Combos pass ported onto this build (recorder: J stamps a combo, Y chains). combo_time.gd is preloaded, not a class_name.
Settings: ring "off, no glint"; "Direction arrows and attack markers" toggle.
After a dodge both fighters hold, the enemy dashes in (dash_in, else run, else walk_fwd), then both drift back (dodge_keep.gd). Not in the recorder preview.
Mapper: Height (sprite px; jump arc or held) for idle, poses, movement, defeated; baked by the builder (lift / lift_shape). Rebuild needed.
tests/t_mapper_ui still expects the removed ref_spin control.

## Projectile preview, data manager, song variety (untested by eye)
Preview window: Show = sample fight or one projectile (parried / dodged / held) with live piece tuning; mapper button "Preview and tune this projectile".
Settings > Manage fighter data (data_manager.gd): delete MUGEN data (keeps mapping.json) or the whole fighter.
Imported osu! songs: variety.gd spreads moves and response variants over the notes. Recorder charts are left as authored.

## Song events and auras (untested by eye)
<song folder>/events.json (song_fx.gd): flash, background, bars, lines, shake, zoom, text, aura. Recorder key E edits them (events_panel.gd).
osu! kiai sections add auras, a tint and an opening flash unless auto_kiai is off. In fights: player aura from combo 10, enemy aura under 25% rhythm.
Drawn by fx_view.gd / aura.shader in the fight and the recorder preview. Settings toggle song effects, and flashes and shake, separately.

## Event lane, jumps, held shots, hit reactions, counters (untested by eye)
event_track.gd: events in their own lane above the recorder timeline (drag, resize, Delete, double-click to edit; kiai locked).
Mapper: poses, movement, idle and defeated take a full jump (peak, leave, highest, landing frame and height, come down). Rebuild needed.
Projectile piece: "During a hold note" keep firing / one shot, stays, and "Frame it stays on".
Settings "Enemy only flinches during your counters" (on by default). Counters drive the enemy back (the ground is kept; at the wall both
walk back during the enemy's turn) and zoom in a little.

## Cornering, dodge ground, autoplay, controls, calibration, saved scores (untested by eye)
Push values: top of battle_actors.gd (PUSH TUNING).
Settings "Cornering" (on): the enemy stays pinned; late or early parries and hits cost ground; a cornered enemy turns 4 notes dodge-only.
Dodges keep their ground (whiffs too): no drift or snap back, except against your own wall.
F7 or the fight menu's checkbox: perfect autoplay, not saved. Settings > Controls: keyboard and pad (actions fight_*).
Title: Calibrate timing. Fight menu shows the saved best.

## Trails, chain spacing, wide stage, full songs (untested by eye)
Settings: enemy rhythm can be drained (off = play the whole song, separate bests); ghost copies full / strike only / off, wind-up and
recovery visibility; space out chained attacks (CHAIN_STEP in battle_actors.gd); stage width 1-3 screens (default 2), camera follows.
Ranged attacks: the strike copy shows the release, not the arrival. The recorder preview has none of this.

## Feel and settings (untested by eye)
Settings: counter push % (default 70), same wind-up for every attack (off), own score bonus (separate bests). Controls take several inputs.
Counters: camera leans and tips toward the enemy, black bars. Walk/run/dash now follow real on-screen movement.
Mapper: the jump preview on non-attack sprites can be hidden; Remove the jump button.

## Counter runs, connecting counters, retreat (untested by eye)
Settings "Counters last until you slip" (on): a successful dodge no longer ends a run; a hit or miss does.
While countering, the player stands where the attack's box meets the enemy's body (battle_actors._update_engage).
Every other phrase of a counter the enemy backs away at a walk (_retreat).

## Ghosts in counters, shots keep their path (untested by eye)
Settings "Show ghost copies during counters" (on). An answered shot aims at where the player stood, not where they move to.

## Projectiles pass (checked on aoko and miyako in headless tests; untested by eye)
Staying pieces: "frame it stays on" holds through a hold note; "playback speed"; released so their beat frame lands on the note (no flight wait).
Jump back from any projectile (preset px, lead time), before the hit; you stay and the enemy walks in. Ghost/push version removed.
No placeholder bullets or beams: a ranged move without projectile art strikes up close (warned). Stretch crop fixed.
Preview window: pause, step, scrub, time to beat. Preset "Whole beam (drawn full length)".

## Projectile guide, hold loop, size and opacity (untested by eye)
PROJECTILES.md. Piece fields hold_loop_to, size, opacity. A staying piece turns to face only at the muzzle.

## Swings, step-in, anticipation, inspect mode, hold ranges, finishers, folding (untested by eye)
Parry swings stay up for their animation (0.22-0.5 s). Counter step-in is spread over the time to the note. Anticipation saves at once.
F8 freeze, "." step, F9 overlay (inspect_overlay.gd); a frozen run is not saved. Attack hold: "Loop only a range of frames" (rebuild).
Every phrase's last parry (2+ notes): speed lines (needs song effects on) and a shove. Jump settings fold away in the mapper.
Still to do: attack effects (sparks on melee attacks).

## Big-build warning, kept fighters (untested by eye)
The mapper asks before a build over 400 MB in memory (BIG_BUILD_MB). Settings "Keep fighters loaded between fights" (on, last 3).

## Attack effects, counter wind-up, spacing, maps submenu (untested by eye)
Mapper attack panel "Effects": action, frames, the attack frame it appears on, place, size, speed, opacity, times, behind, follow; several per
attack (attack_fx.gd; rebuild). Counters show the move's wind-up in the last 0.08-0.22 s before the note. The player can no longer end up
level with or past the enemy. Fight menu: songs, with their maps listed under them.

## Nested sequences, rotation, lines, footwork, video (untested by eye; video loop not run)
Sequences can use sequences. Effects and pieces: angle, spin, "place by the drawing's middle". Effects due at once keep their spacing; "extra wait".
Effect suggestions from Explod controllers (rescan the .def). Jumps: "on the ground from frame". Song event "lines" has six styles.
Settings: your footwork (default 40%), dodge distance (70%); perfect parries win a little ground (PERFECT_GROUND).
Fight menu "Render a video of it": frames, cues.wav and make_video.bat in user://video (ffmpeg needed).
