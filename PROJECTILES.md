# Projectiles: how they work and how to tune them

## 1. The idea

A **projectile** is a named set of **pieces**. A piece is one animation plus settings. Exactly one piece is the **hit piece**: the thing timed to the note. The others are decoration (muzzle flash, blast, smoke).

An **attack** fires a projectile. The attack is the fighter's body animation; the projectile is what comes out of it.

Nothing uses collision. The note decides when you are hit, so your job is to make the picture *arrive or peak* at that moment.

## 2. Setting one up

1. In the Mapper, pick the effect's action, set its role to **Projectile part**, give it a name, choose its part and frame range, and press **Assign**.
   - **Flight** (required) is the main animation.
   - **Spawn** plays at the muzzle.
   - **Impact** plays where it hits.
2. Pick the body action, set it as an **Attack** with style **Ranged**, and choose the projectile.
3. Set the **release frame** (the frame the effect leaves the body).
4. Click the large preview where it should come out. This is the **muzzle** (spawn point).
5. Press **Assign**, then **Edit pieces and presets** or **Preview and tune**.
6. Press **Build**. The fight only uses what has been built.

A ranged attack with no projectile art strikes up close instead.

**Kind** (Bullet / Beam) only chooses the starting pieces for a projectile you never edit.

## 3. Timing

- **Travelling shots** (travel, arc, stretch) are released **0.5 s** before the note and reach their destination on it.
- **Staying effects** (stay) have no flight. They start early enough that **Frame on the beat** lands on the note, and the attack releases at that same moment.
  - `lead = time of the beat frame ÷ speed − offset` (kept between 0.02 and 2 s)
- A parried travelling shot disappears. A dodged one flies on for 0.5 s. One that lands lingers 0.2 s.

## 4. Presets

| Preset | What you get | Use for |
|---|---|---|
| Bullet | travelling loop, muzzle flash, impact blast | fireballs, knives |
| Beam | a short segment tiled from muzzle to you, plus flash and tip | beam art made to repeat |
| Whole beam | one staying picture at the muzzle | beam art already drawn full length |
| Ground burst | staying effect in front of the enemy | pillars, stomps |
| Rain | four shots falling from above | meteors, swords |
| Grenade | arcing shot, blast at your feet | bombs |

A preset **replaces** all the pieces.

## 5. Every setting

### Which frames

| Setting | Meaning |
|---|---|
| Action number | the MUGEN animation this piece uses |
| From frame / To frame | the slice used, numbered as on the Mapper's scrubber; To = -1 means the last |
| This one hits | makes this the hit piece; the others switch off |

### Where

| Setting | Meaning |
|---|---|
| Starts at | the point the piece is placed on (table below) |
| Goes to | the destination for travel, arc and stretch |
| Distance in front (px) | only for `front` and `above_front`; default 200 |
| Nudge forward (px) | moves it toward you; negative moves it back |
| Nudge down (px) | positive is down, negative is up |

| Point | Where it is |
|---|---|
| muzzle | the spawn point you clicked |
| feet | the enemy's feet |
| front | on the ground, "Distance in front" ahead of the enemy |
| target | your body, at the height of the attack's direction |
| target_feet | your feet |
| above_target | 420 px above your feet |
| above_front | 420 px above the `front` point |

The piece is placed by its **own MUGEN axis** (the origin the artist gave it), not by its middle. If it sits off-centre, use the nudges.

If you jump back, a staying burst aimed at you still goes off where you **were**.

### Movement

| Value | Behaviour |
|---|---|
| stay | plays in place |
| travel | moves in a straight line to "Goes to" |
| arc | the same, rising 160 px in the middle |
| stretch | repeats the picture from start to destination, cutting the last copy to fit |
| follow | rides on the hit piece (decoration only) |

### When (decoration pieces only)

| Appears | Starts |
|---|---|
| before | early enough to finish as the shot is released |
| fire | at release |
| impact | on the note (skipped if you dodged and it is placed on you) |

### Playback

| Setting | Meaning |
|---|---|
| Plays (once / loop) | decoration pieces. A looping one lasts as long as the hit piece |
| Delay or head start (s) | shifts the start; negative is earlier. A travelling hit piece ignores it |
| Frame on the beat | **staying hit piece only**. The frame showing on the note. **0 = first frame** |
| Playback speed | 1 = as drawn, 0.5 = half speed, 2 = double |

### Hold notes

| Setting | Meaning |
|---|---|
| During a hold note | travel / arc only fire again every 0.12 s with "keep firing". "one shot, stays" sends one and keeps it there |
| Frame it stays on | the frame used during the hold. **1 = first frame**, 0 = off. Travel, arc and stretch also need "one shot, stays" |
| Hold: loop up to frame | 0 or the same frame = freeze. A higher number loops from "Frame it stays on" to this one |

Example: stays on 14, loop up to 18 → plays 1–13, loops 14–18 while you hold, then plays out.

With "Frame it stays on" at 0, a staying piece loops its whole animation during the hold.

### Look

| Setting | Meaning |
|---|---|
| Size | 1 = as drawn. Scales around the piece's axis |
| Opacity | 1 = solid, 0.5 = see-through |
| Drawn (front / behind) | behind puts it under the fighters |
| Turn to face its path | rotates moving pieces. A staying piece turns only if it starts at the muzzle |

### Copies

| Setting | Meaning |
|---|---|
| Copies | how many |
| Space between copies (px) | spread left to right |
| Time between copies (s) | one after another |

### Your reaction (whole projectile, not one piece)

| Setting | Meaning |
|---|---|
| Player jumps back (px) | how far you get clear. 0 = automatic, which only applies to staying effects at front, feet or target_feet |
| ...this long before the hit (s) | when the jump starts; default 0.25 |

You stay where you land and the enemy walks in. The preview steps you home again, because it shows each attack by itself.

## 6. Tuning order

Use **Preview and tune**, tick **Pause**, and scrub to **ON THE BEAT**.

1. **Placement:** Starts at, then the nudges.
2. **Peak:** Frame on the beat (staying), so the biggest frame shows on the beat.
3. **Readability:** Speed (aim for at least 0.3 s on screen), then Size, Opacity, Drawn.
4. **Hold:** switch Show to Held and set the hold frames.
5. **Jump back:** distance, then lead time.
6. **Build**, then try it in a fight.

## 7. Big effects in a real game

Fighting games draw effects huge because the hit is meant to fill the screen. A rhythm game needs you to see yourself and read the timing, so:

- Set large beams to **behind**, or opacity around 0.7.
- Scale them to roughly the fighter's height (Size 0.4–0.7 is a good first try).
- Let the biggest frame land **on** the beat, not before it. Big before the beat hides the cue.
- Save full-size, solid effects for rare moments, like a finisher or a chorus.

## 8. Troubleshooting

| Problem | Check |
|---|---|
| Tilted | a travel / arc / stretch piece with "Turn to face its path", going to a higher or lower point |
| Beam looks cut off | full-length art set to stretch: use stay at muzzle |
| Too fast to see | lower Playback speed |
| Comes out late or early | Frame on the beat (staying), or release frame |
| Wrong place | Starts at, then nudges |
| Change shows in preview but not the fight | press Build |
