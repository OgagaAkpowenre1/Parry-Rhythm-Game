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
