# Merge notes (A = MUGEN data/tools, B = fight runtime)

## What to copy
All 12 .gd files in this zip go in the project root (4 are the A side, 8 the B side; 3 of them are new:
battle_actors.gd, battle_judge.gd, battle_projectiles.gd). Optional cleanup: old_battle.gd, old_battle_1.gd, todo.gd.
Not included: B's test files (b1_check.gd, character_v2_test.json, proj_test_pack.zip) and A's test scripts.

## Check this first
In the project you sent, `Main.tscn` attaches **res://Main.gd** as the battle script, and Main.gd is an older copy of
battle.gd (no mirroring code, and none of B's work). B's changes only take effect if the scene uses **res://battle.gd**.
If your Main.tscn still says Main.gd, point it at battle.gd (or keep only one of the two files). I did not touch the scene.

## Mismatches between A and B that the merge fixed
1. Role table key: A writes `role_anims` ("roles" is the old ["enemy","player"] list that menu.gd reads); B read a
   "roles" dictionary. character_pack.gd now reads `role_anims`, and still accepts a "roles" dictionary.
2. A one-frame pose (what the mapper has always made) now gets no animation entry (mugen_builder.gd). Otherwise B's
   "play once, then idle" rule would show it for only a few ticks. It keeps the old pose + recovery frames.
3. `phases` was unknown to B: character_pack.gd now keeps it (anim_skip) and fight_kit.gd's player_anim_at starts a
   strike/dodge/hit animation at its first contact frame, because the player has no wind-up time.
Everything else lined up as built: move style / fire_frame / muzzle, projectiles (fly, spawn, impact, beam =
tail/body/head), facing, anchor and canvas.

## Tested together (headless Godot 3.6.2, synthetic fighter, no real MUGEN files)
Builder (with projectiles, ranged and melee attacks, animated and one-frame poses) -> verify() -> CharacterPack
(0 warnings) -> real battle.gd driven through a 16-note chart with key presses and a hold note, ranged and
melee variants: no script errors. Mapper flow also re-run on the merged tree.
Not tested: real MUGEN characters, real audio or key presses, the mapper's on-screen spawn marker, sfx (the .wav
files were not in my copy, so Godot printed missing-file errors for them there).

## Sprite size (added after the merge)
MUGEN fighters are not meant to be one height, and this does not force them to be. HD fighters used to come out several
times too big because the .def's size information was ignored. Now:
- The importer (and the "Scan .def" button) reads `localcoord` and `xscale` from the .def. A fighter with no mapping yet
  starts at scale = 2 x (320 / localcoord width) x xscale (2 for a normal fighter, 0.25 for localcoord 1280,720 and xscale 1).
  An existing mapping keeps its own scale. "Use the scale the .def asks for" applies it on demand.
- The scale can be any number from 0.05 to 16. Whole numbers stay pixel-crisp exactly as before (the same images as the old
  builder at scale 2). Other numbers above 1 enlarge crisply then shrink smoothly; below 1 is smooth, with the transparent
  edges cleaned first (no dark halos). A "Resize" menu can force crisp or smooth.
- Optional fit to height: "Fit to this height" sets the scale so the fighter stands N px tall in the game, and "Take the
  height of another built fighter..." fills N from another character.json (each build now records its `height`, so older
  builds need one rebuild before they can be used that way).
- The mapper shows the standing height and what the .def asks for, and zooms the preview out for big sprites.
- The built character.json has a new optional key `height` (standing height in px). Projectiles and the spawn point
  are scaled with the same factor.

## Before you play
Back up mapping.json files first (v2 format). Existing fighters need a rebuild in the mapper to get the new
character.json; "Scan .def for projectile hints" once per fighter if you want the CNS suggestions.
