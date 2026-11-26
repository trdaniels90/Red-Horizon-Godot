# Godot port: plan

Repository `trdaniels90/Red-Horizon-Godot` (moved here from `mobile-rts`, branch `claude/godot-port`). The JS game (`mobile-rts`) stays the released game until the owner says otherwise.
Owner's picks (2026-11-26): start with a map, Construction Yard, Ore Refinery, Power Plant, Barracks and infantry only,
get the animations right first; no online functions yet, but plan for them.

## Steps

1. **Done (2026-11-26):** map, the four structures, four infantry types, animation rig, combat, sidebar, touch and
   mouse controls, a stand-in computer opponent, the animation test bench, a headless test.
2. **Infantry polish (next):** prone/crawl under fire, flinch on hits, gathering into formation, the rest of the
   infantry (MG Team, Sniper, Flamethrower, Specialist), sounds.
3. **Vehicles:** War Factory, Ore Truck (and real ore income, replacing the $6/s per Refinery stand-in), tanks.
   Vehicles get a turret/hull rig like the soldiers.
4. **Fog of war and the real computer opponent** (port `mobile-rts` `src/ai.js`: build order, army mix, attack waves).
5. **Maps:** port `mobile-rts` `src/maps.js` layouts and the editor's map format, so custom maps load in both.
6. **Saves**, menus, Field Manual, debrief, Supabase match reports and accounts (Godot's `HTTPRequest` talks to the same
   Supabase REST endpoints).
7. **Online** (below).
8. **Exports:** iOS (needs a Mac with Xcode), Windows, Mac, web.

## Online play (planned, not built)

The JS game runs the battle on a host (a phone or the Fly.io server; in `mobile-rts`: `src/netcore.js`, `server/`) and sends each player
only what their side can see; guests send orders. Keep the same shape:

- **Keep the simulation separate from drawing.** All rules live in `Game`, `infantry.gd`, `building.gd`, `production.gd`;
  drawing lives in `soldier_rig.gd`, `building.gd` `_draw`, `fx.gd`. A guest's copy only needs positions, facings,
  animation states and health to drive the rigs. Keep new rules out of the drawing code.
- **Orders as data.** Every player action should go through one function per order (move, attack, attack-move, build,
  place, queue) taking plain values, so a network message can call the same function. Today these are `order_move`,
  `order_attack`, `order_amove` (infantry.gd), `start_structure`, `queue_infantry` (production.gd) and
  `Game.place_building`. Give units ids before online work starts (an int counter in `Game`).
- **Fixed tick.** Move the simulation to `_physics_process` at a fixed rate (15 or 30 Hz) before online work, so host and
  server agree.
- **Transport.** Godot's `WebSocketPeer` can talk to the existing Node server (`mobile-rts` `server/server.js`); the message format
  would need a Godot-side reader. Or a headless Godot server (`--headless`) on Fly.io running the same scripts, which
  keeps the rules in one language. Decide when step 7 starts; the second is simpler to keep in sync.
- **Phone to phone** (the JS game's Supabase Realtime + WebRTC fallback): Godot has `WebRTCPeerConnection` (a plugin on
  some platforms). Lower priority than the server.
