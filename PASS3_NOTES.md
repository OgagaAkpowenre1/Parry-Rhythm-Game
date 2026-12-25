# Pass 3: HUD on the screen, a scoring screen, saved bests

Only the changed and new files are here (the game-feel chat is editing the same battle files). Copy them over the project.
`pass3_hooks.patch` is the whole of the edits made to files that other work also touches (`battle.gd`, `battle_judge.gd`,
`calibration.gd`), as a patch against the pass-2 versions, so it can be reapplied on top of a newer `battle.gd`.

## New files
- `battle_score.gd` (BattleScore): records the fight note by note: PERFECT (a press within 35 % of the window) / GOOD, combo, points
  (300 / 100, a hold adds 200, times a combo multiplier that grows 2 % per note up to x2, counted from the second note),
  timing offsets, accuracy per direction, a strip of every note, and the grade (S / A / B / C / D from accuracy:
  S needs 95 % and no misses, A 90, B 80, C 65). It also holds the **score book**: the best run of each song and fighter pair,
  in `user://scores.json`.
- `battle_hud.gd` (BattleHud): the HUD on its own CanvasLayer. The rhythm bar hangs from the top edge, the hit meter stands above
  the bottom edge (both stay centred when the window changes), the score is in the top-left corner and the combo in the top-right.
  The meters' own drawing code is unchanged. It also puts the battle's message label (countdown, PARRY!, MISS) on a Control root.
- `battle_results.gd` (BattleResults): the results screen. Title, grade, points, accuracy, max combo, new-best or best-so-far,
  counts, a histogram of how early or late every press was, a strip with a mark for every note, accuracy per direction, and
  Play again / Menu buttons (Enter and Esc still work). It scrolls when the window is too small for it.

## Hooks in shared files (see the patch)
- `battle.gd`: `var score = BattleScore.new()`, `var hud`; the HUD is created in `_ready` and the two meters are mounted in it instead of
  being positioned from the window size at start-up; the message label is handed to the HUD; `_show_results()` now just calls
  `BattleResults.show(self)` (about 30 lines of text-label code are gone).
- `battle_judge.gd`: five one-line calls into `host.score` (parry, dodge, hold first press, hold completed, miss).
  The old `stats` and timing counters are untouched and still agree with the new score (a test checks it).
- `calibration.gd`: its label is under a screen-anchored Control root, so it follows the window.

## Something worth knowing
In Godot 3, anchors do nothing unless the parent is a Control. The battle's message label and the calibration label were
anchored under Node2D parents, where the anchor area is 0 x 0, so they were really fixed pixel positions. That is fixed for both.
The menu was already fine: its box fits down to 800 x 600.

## Not verified
How any of it looks (colours, spacing, fonts), only that it is laid out inside the window at 800x600, 1280x720, 1920x1080,
1000x1000 and 2400x800, that the numbers are right, and that a whole fight feeds the score. The HUD still shows score and combo on
screen all the time: say if you would rather it were optional.

## Next
Pass 3 leaves the stretch settings to you (PASS1_NOTES.md): the layout now follows any window size, but `2d` stretch with `expand`
is what keeps text and the fighters the same relative size.
