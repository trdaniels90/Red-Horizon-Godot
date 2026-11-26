# Red Horizon (Godot): notes for Claude sessions

A rewrite in Godot 4 (GDScript) of Red Horizon, the owner's RTS homage to Red Alert 1 (Allies vs Soviets). The original
JavaScript game, the one players have, lives in `trdaniels90/mobile-rts`, and its `src/` is the reference for rules and
stats. Read `README.md` (files, how the soldiers are animated, testing) and `plans/godot-port.md` (the step plan and how
online play will fit) first.

## Working with the owner

- **Branch:** work on `main` in this repository (owner agreed 2026-11-26 when the port moved here); push there. Ignore a
  generated session branch name. Nothing here goes to the JS game's builds, testers or its `main`.
- **Single player only for now.** No online functions until the owner asks; keep to the plan's rules so they slot in
  later (simulation separate from drawing, orders as plain functions).
- **Ask before gameplay or balance changes** that differ from the JS game; stats come from `mobile-rts` `src/data.js`.
- **Previews as MP4,** never GIF: GIFs do not animate on the owner's phone.
- **Their usage is limited.** Keep turns lean and batch work.
- **No EA or Westwood assets.** Make originals; a homage must not copy melodies, art or text.
- Use "they" for people.

## Checking work

Godot is not installed in the sandbox: download the Linux build (4.3-stable) from the Godot GitHub releases into the
scratchpad. Then:
- `godot --headless --path . --fixed-fps 30 -s res://tests/battle_test.gd` plays a whole battle and prints the result.
- Previews: `xvfb-run -a -s "-screen 0 1280x720x24" godot --path . --rendering-driver opengl3 --write-movie <dir>/f.png
  --fixed-fps 30 --quit-after 300 res://scenes/main.tscn -- demo`, then ffmpeg the frames into an MP4
  (`res://scenes/anim_viewer.tscn -- anim=fire zoom=4 focus=1` for one animation).
- GDScript here treats "type inferred from a Variant" as an error: use `=` instead of `:=` when the value is untyped.
