class_name TestSystems
extends RefCounted

## The systems under Routing and Enemies, wired as Simulation wires them, for the system-level
## tests the Simulation seam cannot reach (routing exactness, movement rules).

var settings: Settings
var map: MapData
var occupancy: Occupancy
var piles: Piles
var run_state: RunState
var buildings: Buildings
var structures: Structures
var power_grid: PowerGrid


func _init(run_settings: Settings, run_map: MapData) -> void:
	settings = run_settings
	map = run_map
	occupancy = Occupancy.new(map.width, map.height)
	piles = Piles.new(settings, map, occupancy)
	run_state = RunState.new(settings)
	power_grid = PowerGrid.new(settings, map)
	buildings = Buildings.new(settings, map, occupancy, piles, run_state, power_grid, Ids.new())
	structures = Structures.new(map, occupancy, piles, buildings, run_state)


## The fields, seeded from the base or from [param seeds] (each cell's miner id).
func routing(seeds: Dictionary[Vector2i, int] = {}) -> Routing:
	return Routing.new(settings, map, occupancy, piles, structures, seeds)


func enemies(run_routing: Routing, rng: RandomNumberGenerator) -> Enemies:
	return Enemies.new(settings, map, occupancy, piles, run_routing, structures, rng)


## Builds a tower for free, or returns null when it cannot be placed.
func build_tower(origin: Vector2i) -> Buildings.Building:
	run_state.add_gold(settings.tower_cost)
	return buildings.build(Buildings.TOWER, origin)
