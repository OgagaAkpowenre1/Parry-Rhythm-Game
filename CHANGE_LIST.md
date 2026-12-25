# Rhythm game: change list

Godot 3 project. When starting a new chat, upload your **current** project (with the earlier updates applied) and this file.

## Decided, still to build (suggested order)
3. **Movement, stage 2:** jumping past each other to swap sides (mirror the whole fight scene, steady camera, only with time to land), and both Left and Right deflecting side attacks. Stage 1 (move pool, two-fighter moves, per-song settings; `move_director.gd`) is built and needs tuning by eye.
4. **Timing ring assist levels:** full, fading (with the hit or with a streak), off (the enemy glints before each strike). Harder can score more.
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
