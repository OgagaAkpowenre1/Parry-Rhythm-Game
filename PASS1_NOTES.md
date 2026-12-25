# Pass 1: what is in this zip and what to do

Copy everything over the project root (it keeps the folder layout; `tests/` is new). 15 scripts changed or are new:
`battle_pause.gd`, `fight_preview.gd` (new); `battle.gd`, `song_library.gd`, `mugen_builder.gd`, `mugen_mapper.gd` (changed this pass);
the rest are the merged files from before, repeated so one copy brings the project fully up to date.

## New
- **Pause menu**: Esc (or switching to another window) pauses the fight and the song. Resume counts 3-2-1 before it goes on;
  also Restart, Calibrate, Quit to menu. Esc used to leave the fight immediately. Built from Controls, so it fits any window.
- **Build and preview fight** (mapper): builds into user://preview (your real build folder is untouched) and plays a sample chart
  with autoplay in a window. An enemy-only fighter is paired with the first built fighter that can be the player.
- **Portraits**: every build writes `portrait.png`, a tight crop of the idle pose; the select list uses it instead of the whole idle
  frame with its empty margin. Existing fighters get one the next time you build them.
- **HANDOFF.md** and **tests/** (329 checks). See tests/README.md.

## Do by hand (the assistant cannot see your project settings or scenes)
1. **Stretch settings.** Project Settings, Display, Window, Stretch: mode `2d`, aspect `expand`. In project.godot that is, in the
   `[display]` section (keep your own width and height if you already have them):

       window/size/width=1280
       window/size/height=720
       window/stretch/mode="2d"
       window/stretch/aspect="expand"

2. **Scene check.** If `Main.tscn` line 3 says `res://Main.gd`, change it to `res://battle.gd`, then delete `Main.gd`.
3. **Cleanup.** Delete `old_battle.gd`, `old_battle_1.gd`, `todo.gd`.
4. **Git (optional).** Find the big file:
   `git rev-list --objects --all | git cat-file --batch-check='%(objecttype) %(objectname) %(objectsize) %(rest)' | awk '$1=="blob"' | sort -k3 -nr | head -5`
   - history does not matter: delete the `.git` folder and `git init` again, with a `.gitignore` of `.import/`, `*.translation`, `/builds/`;
   - it is an old or deleted file: back up the folder, `pip install git-filter-repo`, `git filter-repo --path THE/FILE --invert-paths`,
     then `git reflog expire --expire=now --all && git gc --prune=now --aggressive` (commit hashes change; a remote needs a force push);
   - it is a file you still use: it cannot shrink; move it to Git LFS or keep it out of the repo;
   - just sharing the project: leave `.git` out of the zip.
5. **Run the tests** once: `GODOT=/path/to/godot ./tests/run_all.sh`. All four should pass.

## Not verified
The pause menu's look and feel, the preview window's layout, and the window-focus auto-pause could only be checked as logic in headless Godot.
