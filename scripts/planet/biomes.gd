class_name Biomes
extends RefCounted
## The planet's environments: what each biome is called, how it treats roots and soil, and its
## danger. WorldHeight decides which biome a place belongs to (climate_at / biome_at); this file
## only holds the per-biome numbers, so balancing happens in one table.
##
## Soil and root numbers are multipliers on the temperate valley's values, which stay exactly 1.0
## so the starting valley plays as before.

enum { SEA, TEMPERATE, BOREAL, TUNDRA, ICE, ALPINE, DESERT, SAVANNA, JUNGLE, SWAMP, STEPPE }

## name, water capacity, nutrients, water refill speed, root cost per meter, danger
const INFO := {
	SEA: ["Sea", 1.0, 1.0, 1.0, 1.0, ""],
	TEMPERATE: ["Temperate woodland", 1.0, 1.0, 1.0, 1.0, ""],
	BOREAL: ["Boreal forest", 1.0, 0.75, 0.8, 1.3, "frost"],
	TUNDRA: ["Tundra", 0.8, 0.45, 0.5, 1.8, "frost"],
	ICE: ["Ice sheet", 0.5, 0.15, 0.2, 2.6, "frost"],
	ALPINE: ["Mountains", 0.6, 0.5, 0.6, 2.2, "rockslide"],
	DESERT: ["Desert", 0.3, 0.5, 0.15, 0.8, "heat"],
	SAVANNA: ["Savanna", 0.6, 0.8, 0.5, 1.0, "wildfire"],
	JUNGLE: ["Jungle", 1.3, 1.25, 1.6, 1.4, "rot"],
	SWAMP: ["Swamp", 1.6, 0.6, 2.0, 1.1, "rot"],
	STEPPE: ["Steppe", 0.55, 0.9, 0.45, 0.9, "wildfire"],
}

## What each danger does, for the HUD and the skill tree.
const DANGERS := {
	"frost": "Frozen ground: roots here drink nothing on cold nights, and in tundra and ice the cold hurts you.",
	"heat": "Scorching sand: roots here lose water to the heat by day.",
	"rot": "Waterlogged ground: roots here slowly rot, hurting the tree's health.",
	"wildfire": "Dry grass burns: fires start in the dry season and burn shallow roots.",
	"rockslide": "Loose rock: slides now and then cut the roots running across a slope.",
}


static func name_of(biome: int) -> String:
	return INFO[biome][0]


static func water_cap_mult(biome: int) -> float:
	return INFO[biome][1]


static func nutrient_mult(biome: int) -> float:
	return INFO[biome][2]


static func refill_mult(biome: int) -> float:
	return INFO[biome][3]


static func root_cost_mult(biome: int) -> float:
	return INFO[biome][4]


static func danger_of(biome: int) -> String:
	return INFO[biome][5]


## Picks the biome from temperature (deg C at the ground), moisture (0 dry to 1 wet) and height.
static func classify(temp: float, moist: float, height: float, water_level: float) -> int:
	if height < water_level:
		return SEA
	if temp < -9.0:
		return ICE
	if height > 900.0 and temp < 4.0:
		return ALPINE
	if temp < -1.0:
		return TUNDRA
	if temp < 6.0:
		return BOREAL if moist > 0.3 else TUNDRA
	if temp < 19.0:
		if moist < 0.18:
			return DESERT
		if moist < 0.33:
			return STEPPE
		if moist > 0.86 and height < 60.0:
			return SWAMP
		return TEMPERATE
	if moist < 0.28:
		return DESERT
	if moist < 0.52:
		return SAVANNA
	if moist > 0.88 and height < 60.0:
		return SWAMP
	return JUNGLE
