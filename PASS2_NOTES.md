# Pass 2: variants, and the importer rewrite

## What is new
- **Named, ordered attacks.** Every attack has a name (made up as up_1, side_2 ... or typed in the mapper). It is the move's id in
  character.json. Of the attacks of one direction the first in the mapping is the default; "Make this the default for its
  direction" moves one to the front.
- **Charts can choose.** A note can say `move` (the enemy's attack by name), `response` (the player's answer by name) or `variant`
  (a number: 0 default, 1 second ...). In the recorder: select a note and press **M** (cycle its move) or **N** (cycle its
  response). osu! charts set `variant` from each hit object's sample set: normal or unset = default, soft = 1, drum = 2.
  (The hit-sound bits are not used: the "hitsound" kind mode already gives whistle / finish / clap other meanings.)
- **A note that names nothing gets the default.** The game used to rotate through a direction's moves; it no longer does. A
  character with several up attacks will only use the first until notes ask for the others.
- **Response variants.** A hit / strike / dodge slot can hold more than one animation. In the mapper's Pose box tick "Add as
  another variant", name it and Assign; the list below shows the slot's animations (first = default) with "Make the selected
  one the default" and "Remove". A one-frame variant shows for at least the hold time.
- **Importer-proof.** `mugen_hints.gd` (new) now holds the .def size and state-file scan, reading files as bytes (UTF-8, UTF-16,
  Latin-1) because `File.get_as_text()` returns "" for anything else. Blank frames (`"sprite": null`, a missing sprite, an image
  that will not load) are tolerated everywhere: the list tags them [blank], the preview says so, the builder builds around them
  (an all-blank idle / pose / attack is a checklist problem), and a new **Import report...** button shows the importer's
  `import_report` and warnings. A frame time of 0 now shows for one tick.
- `mugen_importer.gd` is back to the version the importer chat started from plus ONE hook line in `import_def`.

## The importer rewrite is merged
The importer chat's `mugen_importer.gd`, `mugen_sff.gd`, `mugen_air.gd` and the new `mugen_text.gd` are in this zip. Two things
were reconciled: its importer still carried its own copy of the projectile-hint scan (it started from the version before
`mugen_hints.gd` existed), so that copy was removed and `import_def` now calls `MugenHints.scan_and_write` (one source of truth;
`MugenHints` reads text through `MugenText`); and its `_find_rel` helper, which the file lookup needs, was kept. A new test
(`t_import.gd`) imports a tiny real fighter end to end: an SFF v1 with PCX sprites, an .air with a missing sprite and a time-0
frame, a Latin-1 .def with localcoord / xscale, and a .cns with a projectile.

## Paste this to the importer chat (already followed; keep it for any later round)
> Read HANDOFF.md, section "Importer contract". Keep `import_def` / `import_files` and the result keys `ok, problems, json, dir`
> (and `name, actions, sprites, attack_actions, warnings` if you can); keep fighter.json's shape, with `"sprite": null` for a frame
> with no sprite and an optional `import_report` dictionary. Do not touch `mugen_hints.gd`; do not read .cns or work out fighter
> size in the importer: the size comes from the .def's localcoord and xscale and is applied by the builder / mapper, and
> fighters are NOT scaled to one height (section 6 of the brief is out of date). Read state and .def text as bytes. After a
> successful import call `MugenHints.scan_and_write(def_path, res["dir"])` (one line). A frame time of 0 may be kept as 0: it is
> handled downstream. Send back the changed files only.

## Not verified
Real MUGEN characters (the importer was only run on a tiny made-up fighter; SFF v2 compressed formats, odd palettes and the
fallbacks for unusual .defs have not been seen by this chat's tests), real audio, how the new mapper controls look on screen,
and the recorder keys with a real song (only the key handlers were driven). Please re-try the fighters that failed before and
send the importer chat any that still fail, with the Import report text.
