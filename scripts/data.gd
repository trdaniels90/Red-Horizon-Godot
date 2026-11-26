extends Node
## Stats copied from the JavaScript game (src/data.js), so the numbers match.
## The JS game uses 24 px cells; this port uses 32 px cells, so speeds and ranges are scaled by SCALE.

const CELL := 32
const SCALE := CELL / 24.0
const BUILD_UP := 2.5          # seconds a structure takes to rise once placed (data.js BUILD_UP)
const PLACE_REACH := 2         # cells from your own structures where you may place a new one

## Damage multipliers per armour class (data.js WARHEADS, the ones infantry use).
const WARHEADS := {
	"RF": {"inf": 1.0, "bld": 0.07},   # rifles
	"AT": {"inf": 0.3, "bld": 0.6},    # rockets
	"GR": {"inf": 0.6, "bld": 1.0},    # grenades
}

## w/h in cells. power: + produces, - consumes. exit: infantry leave from the cell below the middle.
const STRUCTURES := {
	"cy":       {"name": "Construction Yard", "w": 3, "h": 3, "hp": 2500, "power": 0,   "cost": 2500, "req": [],        "sight": 6},
	"power":    {"name": "Power Plant",       "w": 2, "h": 2, "hp": 400,  "power": 100, "cost": 300,  "req": ["cy"],    "sight": 4},
	"refinery": {"name": "Ore Refinery",      "w": 3, "h": 2, "hp": 900,  "power": -40, "cost": 2000, "req": ["power"], "sight": 4, "exit": true},
	"barracks": {"name": "Barracks",          "w": 2, "h": 2, "hp": 500,  "power": -20, "cost": 300,  "req": ["power"], "sight": 4, "exit": true},
}
const BUILD_ORDER := ["power", "refinery", "barracks"]

## speed in JS px/s (scaled on use), range in JS px (scaled on use), sight in cells.
const INFANTRY := {
	"rifle":     {"name": "Rifle Infantry", "factions": ["allies", "soviets"], "cost": 100, "hp": 50, "speed": 32, "sight": 4,
		"weapon": {"dmg": 7, "rof": 1.3, "range": 120, "wh": "RF", "proj": "bullet", "burst": 3, "gap": 0.11, "splash": 14}},
	"grenadier": {"name": "Grenadier", "factions": ["soviets"], "cost": 160, "hp": 50, "speed": 40, "sight": 5,
		"weapon": {"dmg": 42, "rof": 2.0, "range": 100, "wh": "GR", "proj": "grenade", "splash": 14}},
	"rocket":    {"name": "Rocket Soldier", "factions": ["allies", "soviets"], "cost": 300, "hp": 45, "speed": 32, "sight": 5,
		"weapon": {"dmg": 35, "rof": 1.5, "range": 120, "wh": "AT", "proj": "rocket"}},
	"engineer":  {"name": "Engineer", "factions": ["allies", "soviets"], "cost": 500, "hp": 25, "speed": 32, "sight": 4},
}
const INFANTRY_ORDER := ["rifle", "grenadier", "rocket", "engineer"]

## The look (Company of Heroes style: muted colours, one low sun from the upper left).
## Shadows fall toward the lower right: offset in px per px of height above the ground.
const SHADOW_DIR := Vector2(0.62, 0.34)

const FACTION_COLORS := {
	"allies":  {"team": Color(0.36, 0.52, 0.78), "uniform": Color(0.42, 0.47, 0.34), "trousers": Color(0.33, 0.37, 0.27), "helmet": Color(0.36, 0.41, 0.29)},
	"soviets": {"team": Color(0.74, 0.24, 0.18), "uniform": Color(0.56, 0.48, 0.34), "trousers": Color(0.44, 0.37, 0.26), "helmet": Color(0.35, 0.38, 0.28)},
}

func build_time(cost: float) -> float:
	return max(3.0, cost / 1000.0 * 24.0)   # data.js buildTime
