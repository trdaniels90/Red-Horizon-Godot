# Red Horizon, Godot port

A rewrite of Red Horizon in Godot 4 (GDScript). The JavaScript game, still the released one, lives in its own
repository, `trdaniels90/mobile-rts`; this port started there (2026-11-26) and moved here.

## Open and play

1. Install Godot 4.3 or later (the standard build, not .NET): https://godotengine.org/download
2. In the Project Manager choose **Import**, pick `project.godot` in this repository, then press **Run** (F5).

Controls: tap or click a soldier to select (shift-click adds), tap the ground to move, tap an enemy to attack.
Drag pans on a phone (turn on **Box select** to drag a box instead); with a mouse, left-drag draws a box,
right-click deselects or cancels placing, the middle button or WASD/arrows pan, the wheel or a pinch zooms.
Structures: tap one in the sidebar to build it, tap it again when it says READY, then tap the map to place it
(green = allowed, within 2 cells of your own structures). **Animations** opens the animation test bench.

## What is in it (first step)

- One 48x48 map: grass, dirt, three ore fields, woods and rocks that block movement.
- Construction Yard, Power Plant, Ore Refinery, Barracks: stats from the JS game's `src/data.js`, built and placed Red Alert
  style, rising on scaffolding for 2.5 s, each with its own small animations (crane, smoking stacks and a glowing
  window that goes dark on low power, filling silos and an ore belt, a flag). Damaged ones smoke; low power
  halves build speed; damaged plants make less power.
- Infantry: Rifle Infantry, Grenadier (Soviets), Rocket Soldier, Engineer, with the JS game's stats.
- A small computer opponent (Soviets) that trains infantry and attacks in squads of five. Not the real AI yet.

### Stand-ins until later steps

- **Income:** each Refinery adds $6 a second, because Ore Trucks are vehicles. The ore fields are only drawn for now.
- No fog of war, no sounds, no saves, no online play.

## The look (3D)

Aimed at the feel of Company of Heroes (only the feel; nothing is copied). The battle is drawn in 3D by
`scripts/view3d.gd`, which only reads the game state, so the rules are untouched and still run on the flat map
(the old 2D drawing is kept but hidden). One map cell is one 3D unit.

- **Camera:** perspective, on a "crane": zoomed out it looks down steeply, zoomed in it drops low and level. Pan and
  zoom as before; taps, box select and placing go through the 3D camera.
- **Light:** a low sun from the upper left with real shadows, filmic tone mapping, haze (fog) into the distance, a
  little glow on fire. `shaders/grade.gdshader` adds the final colour grade, vignette and grain over the view.
- **Ground** (`map.gd` bakes the colours, `shaders/ground.gdshader` adds grit): dry golden grass, a rutted dirt road,
  ploughed fields with broken fences, mud, craters (every explosion paints a new one), gentle hills, and rolling
  country with woods beyond the map edge. Thousands of swaying grass tufts, lumpy trees (`foliage.gdshader`), boulders,
  ore lumps.
- **Structures:** built from simple shapes with weathered, stained, rain-streaked surfaces (`weathered.gdshader`):
  the Construction Yard's hall, cab and turning crane, the Power Plant's cooling towers (smoking while powered) and
  glowing window, the Refinery's hall, silos and conveyor, the Barracks' Quonset hut and sandbags; waving team flags
  (`flag.gdshader`); crates, drums and sandbags around them; damage darkens and scorches them and they smoke.
- **Soldiers:** the same animated skeleton as before (`soldier_rig.gd` `world_joints()`), now drawn as 3D limbs,
  helmet, pack and weapon, with muzzle flashes; bodies sink away after a while.
- **Effects:** tracers, dirt spurts, explosions (flash, earth thrown up, clods, a slow smoke column), rocket trails.
- Headless runs (the test) build no 3D scenery.

## How the soldiers are animated (`scripts/soldier_rig.gd`)

Soldiers are not sprite frames. Each one is a small 3D skeleton (feet, knees, hips, chest, shoulders, elbows,
hands, head, weapon) posed every frame and drawn in the 3/4 top-down view. So:

- **Turning is smooth** in every direction (not 8 or 16 fixed facings), at 9 radians a second.
- **Walking is tied to distance**: the step cycle advances by how far the soldier actually moved, so feet never
  slide, and soldiers slow down for sharp turns.
- **Idle**: breathing, shifting weight, looking around now and then.
- **Aim and fire**: a braced stance; recoil, muzzle flash (rifles: bursts of 3), rocket backblast, and the
  Grenadier's wind-up and throw, with the grenade leaving the hand part way through.
- **Death**: falling backward, falling forward, crumpling at the knees, or (grenades and rockets) being thrown back
  through the air in a flip. Bodies stay for 7 s, then fade.
- Limbs are drawn back to front by depth, so arms and the weapon pass correctly in front of or behind the body.

Tune the look in `soldier_rig.gd` (`STRIDE_AMP`, `LIFT`, heights, colours in `data.gd` `FACTION_COLORS`) and check it in
the Animations scene, which shows every type in 8 directions with Slow and Zoom buttons.

## Files

| File | What it holds |
|---|---|
| `scripts/data.gd` | Stats (autoload `Data`), copied from the JS game's `src/data.js`; 32 px cells, so JS speeds and ranges are scaled by 32/24 |
| `scripts/game.gd` | Game state (autoload `Game`): sides, credits, power, the grid, A* paths (`AStarGrid2D`), combat |
| `scripts/main.gd` | The battle scene: map, bases, camera, touch and mouse controls, placing structures |
| `scripts/infantry.gd` | A soldier's orders, movement, targeting and firing |
| `scripts/soldier_rig.gd` | How a soldier looks and moves |
| `scripts/building.gd` | Structures: drawing, build-up, damage, animations |
| `scripts/production.gd` | Your build queues |
| `scripts/ai.gd` | The stand-in computer opponent |
| `scripts/ui.gd` | Sidebar and buttons |
| `scripts/view3d.gd` | The 3D view: camera, light, terrain, scenery, structure models, soldiers, effects |
| `scripts/map.gd`, `scars.gd`, `fx.gd`, `projectile.gd` | Map colours and scenery positions; craters; effects; rockets and grenades (game side) |
| `shaders/` | Ground, foliage, weathered surfaces, grass, flags, and the colour grade |
| `scripts/anim_viewer.gd` | The animation test bench |
| `tests/battle_test.gd` | A headless play-through (see below) |

## Testing without a screen

```
godot --headless --path . --fixed-fps 30 -s res://tests/battle_test.gd
```
builds a base, trains infantry, fights the computer and prints the result. To record a preview video (needs a
display, or `xvfb-run`): `godot --path . --write-movie out.png --fixed-fps 30 --quit-after 300 res://scenes/main.tscn -- demo` (or `-- overview` for a pass over the enemy base),
then join the frames with ffmpeg. `res://scenes/anim_viewer.tscn -- anim=fire zoom=4 focus=1` records one animation.

The plan for the rest of the port, online play included, is in `plans/godot-port.md`.
