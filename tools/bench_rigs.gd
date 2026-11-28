# Builds the benches' rigs: a rig on a named deposit of the map, with a chain of pylons to it
# from the power grid, each placed on the free buildable cell on the grid nearest the deposit, until
# the rig can be built. Pays for everything, and ticks the sim once a build.
class_name BenchRigs
extends RefCounted

const MAX_PYLONS := 10


## A rig's deposit and its pylon chain, kept so the bench can build either again.
class Rig:
	extends RefCounted

	var origin: Vector2i
	var pylons: Array[Vector2i] = []

	## The id of the rig standing on the deposit, or [constant Occupancy.EMPTY].
	func id(sim: Simulation) -> int:
		var found := sim.buildings.building(sim.occupancy.building_at(origin))
		return found.id if found != null and found.kind == Buildings.RIG else Occupancy.EMPTY


## Builds a pylon chain to the deposit named [param deposit_name] and a rig on it, returning both,
## or null when there is no such deposit. Check [method Rig.id] for whether the rig was built.
static func build(sim: Simulation, deposit_name: String) -> Rig:
	var rig := Rig.new()
	var found := false
	for deposit in sim.map.deposits:
		if deposit.name == deposit_name:
			rig.origin = deposit.area.position
			found = true
	if not found:
		return null
	var area := Rect2i(rig.origin, MapData.DEPOSIT_SIZE)
	for n in MAX_PYLONS:
		if sim.buildings.can_place(Buildings.RIG, rig.origin):
			break
		var cell := _nearest_pylon_cell(sim, area)
		if cell.x < 0:
			break
		rig.pylons.append(cell)
		sim.add_gold(sim.settings.pylon_cost)
		sim.queue_command(Commands.Build.new(Buildings.PYLON, cell))
		sim.tick()
	sim.add_gold(sim.buildings.cost_of(Buildings.RIG))
	sim.queue_command(Commands.Build.new(Buildings.RIG, rig.origin))
	sim.tick()
	return rig


# The cell a pylon can be built on now nearest [param area] by Chebyshev distance, ties to the
# earlier row then column; (-1, -1) when there is none.
static func _nearest_pylon_cell(sim: Simulation, area: Rect2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_distance := 1 << 30
	for y in sim.map.height:
		for x in sim.map.width:
			var cell := Vector2i(x, y)
			if sim.power_grid.cells[sim.map.index_of(cell)] == 0:
				continue
			var dx := maxi(maxi(area.position.x - x, x - (area.end.x - 1)), 0)
			var dy := maxi(maxi(area.position.y - y, y - (area.end.y - 1)), 0)
			var distance := maxi(dx, dy)
			if distance < best_distance and sim.buildings.can_place(Buildings.PYLON, cell):
				best_distance = distance
				best = cell
	return best
