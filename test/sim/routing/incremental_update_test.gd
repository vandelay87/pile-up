extends GdUnitTestSuite

const ROWS: Array[String] = [
	"........................",
	"........................",
	"....#...................",
	"....#.........###.......",
	"....#...................",
	"........................",
	"..........#.............",
	"..........#.............",
	"........................",
	"...................#....",
	"........................",
	"........................",
	"........................",
	"......##................",
	"........................",
	"........................",
	"..............#.........",
	"..............#.........",
	"........................",
	"........................",
	"...#....................",
	"........................",
	"........................",
	"........................",
]
const BASE := Rect2i(11, 11, 2, 2)
const STEPS := 300

var _settings: Settings
var _systems: TestSystems
var _map: MapData
var _occupancy: Occupancy
var _piles: Piles
var _buildings: Buildings
var _routing: Routing
var _rng: RandomNumberGenerator


func before_test() -> void:
	_settings = Settings.load_file(Settings.DEFAULTS_PATH).settings
	_systems = TestSystems.new(_settings, TestMaps.from_rows(ROWS, BASE))
	_map = _systems.map
	_occupancy = _systems.occupancy
	_piles = _systems.piles
	_buildings = _systems.buildings
	_routing = _systems.routing()
	_rng = RandomNumberGenerator.new()
	_rng.seed = 29


func test_both_fields_equal_a_full_rebuild_after_each_random_change() -> void:
	var mismatches: Array[String] = []
	for n in STEPS:
		var cells := _random_change()
		_update(cells)
		if not _matches_full_rebuild():
			mismatches.append("step %d at %s" % [n, cells])

	assert_array(mismatches).is_empty()


func test_with_several_seeds_both_fields_equal_a_full_rebuild_after_each_change() -> void:
	_routing = _systems.routing(_several_seeds())
	var mismatches: Array[String] = []
	for n in STEPS:
		var cells := _random_change()
		_update(cells)
		if not _matches_full_rebuild():
			mismatches.append("step %d at %s" % [n, cells])

	assert_array(mismatches).is_empty()


func test_with_several_seeds_changes_through_a_reseeding_equal_a_full_rebuild() -> void:
	var mismatches: Array[String] = []
	for n in STEPS:
		if n % 50 == 0:
			_routing.set_seeds(_several_seeds() if n % 100 == 0 else _systems.routing().seeds)
		_routing.update(_random_change())
		_routing.advance_rebuild()
		_routing.step(_rng.randi_range(0, 40))
		if n % 10 == 9 and not _routing.is_rebuilding():
			FieldChecks.settle(_routing)
			if not _matches_full_rebuild():
				mismatches.append("step %d" % n)

	assert_array(mismatches).is_empty()


func test_changes_joining_pending_fields_equal_a_full_rebuild() -> void:
	var mismatches: Array[String] = []
	for n in STEPS:
		var cells := _random_change()
		_routing.update(cells)
		_routing.step(_rng.randi_range(0, 40))
		if n % 10 == 9:
			FieldChecks.settle(_routing)
			if not _matches_full_rebuild():
				mismatches.append("step %d" % n)

	assert_array(mismatches).is_empty()


func test_pending_fields_leave_the_old_fields_in_place_until_they_swap_in() -> void:
	var before := _systems.routing()
	var cells := _systems.build_tower(BASE.position + Vector2i(-2, 0)).footprint

	_routing.update(cells)
	var swapped := _routing.step(0)

	assert_bool(swapped).is_false()
	assert_bool(_routing.is_settling()).is_true()
	assert_bool(FieldChecks.routings_match(_routing, before, _map)).is_true()
	FieldChecks.settle(_routing)
	assert_bool(_routing.is_settling()).is_false()
	assert_bool(_matches_full_rebuild()).is_true()


func test_a_tower_built_beside_the_base_equals_a_full_rebuild() -> void:
	var origin := BASE.position + Vector2i(-2, 0)
	_raise_piles_around(BASE.grow(2), Rect2i(origin, Buildings.footprint_size(Buildings.TOWER)))
	var cells := _systems.build_tower(origin).footprint

	_update(cells)

	assert_bool(_matches_full_rebuild()).is_true()


func test_a_tower_losing_hp_bucket_by_bucket_then_destroyed_equals_a_full_rebuild() -> void:
	_raise_piles_around(BASE.grow(3), Rect2i(6, 6, 2, 2))
	var tower := _systems.build_tower(Vector2i(6, 6))
	_update(tower.footprint)
	var changes := 0

	while tower.hp > 0.0:
		_buildings.damage(tower.id, 3.0)
		var cells := _buildings.take_field_changes()
		if not cells.is_empty():
			changes += 1
			_update(cells)
			assert_bool(_matches_full_rebuild()).is_true()

	assert_int(changes).is_equal(6)
	assert_bool(_occupancy.is_occupied(Vector2i(6, 6))).is_false()


func test_a_pile_rising_to_a_wall_and_falling_at_a_tower_corner_equals_a_full_rebuild() -> void:
	var tower := _systems.build_tower(Vector2i(6, 6)).footprint
	_update(tower)
	var beside := Vector2i(8, 8)

	for level in range(1, Piles.WALL_LEVEL + 1):
		_set_level(beside, level)
		_update([beside] as Array[Vector2i])
		assert_bool(_matches_full_rebuild()).is_true()
	for level in range(Piles.WALL_LEVEL - 1, -1, -1):
		_set_level(beside, level)
		_update([beside] as Array[Vector2i])
		assert_bool(_matches_full_rebuild()).is_true()


func test_a_tower_cutting_a_diagonal_parent_edge_equals_a_full_rebuild() -> void:
	var systems := TestSystems.new(
		_settings, TestMaps.from_rows(["....", "....", "....", "...."], Rect2i(0, 0, 1, 1))
	)
	var routing := systems.routing()
	var cell := Vector2i(2, 2)
	assert_vector(routing.parent(Routing.Route.SENSIBLE, cell)).is_equal(Vector2i(1, 1))

	routing.update(systems.build_tower(Vector2i(2, 0)).footprint)
	FieldChecks.settle(routing)

	assert_vector(routing.parent(Routing.Route.SENSIBLE, cell)).is_equal(Vector2i(1, 2))
	assert_bool(FieldChecks.routings_match(routing, systems.routing(), systems.map)).is_true()


func test_changes_batched_in_one_update_equal_applying_them_one_by_one() -> void:
	var one_by_one := _systems.routing()
	for batch_round in 20:
		var batch: Array[Vector2i] = []
		for n in 8:
			var cells := _random_change()
			batch.append_array(cells)
			_update(cells, one_by_one)

		_update(batch)

		assert_bool(FieldChecks.routings_match(_routing, one_by_one, _map)).is_true()
	assert_bool(_matches_full_rebuild()).is_true()


func test_an_update_after_a_worker_rebuild_swaps_in_equals_a_full_rebuild() -> void:
	_raise_piles_around(BASE.grow(4))
	for y in _map.height:
		for x in _map.width:
			_set_level(Vector2i(x, y), maxi(_piles.level(Vector2i(x, y)) - 1, 0))
	_routing.start_rebuild()
	for tick in Routing.REBUILD_TICKS:
		_routing.advance_rebuild()
	var cell := BASE.position + Vector2i(-1, -1)
	_set_level(cell, Piles.WALL_LEVEL - 1)

	_update([cell] as Array[Vector2i])

	assert_bool(_matches_full_rebuild()).is_true()


func test_an_unchanged_cell_in_the_batch_changes_nothing() -> void:
	_raise_piles_around(Rect2i(3, 3, 4, 4))
	var before := _systems.routing()

	_update([Vector2i(4, 4), Vector2i(4, 4), Vector2i(0, 0)] as Array[Vector2i])

	assert_bool(FieldChecks.routings_match(_routing, before, _map)).is_true()


func _random_change() -> Array[Vector2i]:
	while true:
		var cell := _random_cell()
		if _map.is_rock(cell) or _map.is_base(cell):
			continue
		if _occupancy.is_occupied(cell):
			_buildings.damage(_occupancy.building_at(cell), _rng.randf_range(1.0, 25.0))
			return _buildings.take_field_changes()
		if _rng.randf() < 0.03:
			var tower := _systems.build_tower(cell)
			if tower != null:
				return tower.footprint
			continue
		var level := _piles.level(cell)
		if level == Piles.WALL_LEVEL:
			_piles.damage_wall(cell, _rng.randf_range(1.0, 15.0))
			return _piles.take_field_changes()
		var rise := level == 0 or _rng.randf() < 0.6
		_set_level(cell, level + 1 if rise else level - 1)
		return [cell] as Array[Vector2i]
	return [] as Array[Vector2i]


func _random_cell() -> Vector2i:
	var near: Rect2i
	match _rng.randi_range(0, 2):
		0:
			near = BASE.grow(1)
		1:
			near = _random_tower_ring()
		_:
			return Vector2i(
				_rng.randi_range(0, _map.width - 1), _rng.randi_range(0, _map.height - 1)
			)
	var clipped := near.intersection(Rect2i(0, 0, _map.width, _map.height))
	return (
		clipped.position
		+ Vector2i(_rng.randi_range(0, clipped.size.x - 1), _rng.randi_range(0, clipped.size.y - 1))
	)


func _random_tower_ring() -> Rect2i:
	var towers: Array[Vector2i] = []
	for y in _map.height:
		for x in _map.width:
			if _occupancy.is_occupied(Vector2i(x, y)):
				towers.append(Vector2i(x, y))
	if towers.is_empty():
		return BASE.grow(3)
	return Rect2i(towers[_rng.randi_range(0, towers.size() - 1)], Vector2i.ONE).grow(1)


func _raise_piles_around(area: Rect2i, keep_clear := Rect2i()) -> void:
	var cells: Array[Vector2i] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var cell := Vector2i(x, y)
			if not _map.is_rock(cell) and not _map.is_base(cell) and not keep_clear.has_point(cell):
				_set_level(cell, 1 + (x + y) % (Piles.WALL_LEVEL - 1))
				cells.append(cell)
	_update(cells)


func _set_level(cell: Vector2i, level: int) -> void:
	var index := cell.y * _map.width + cell.x
	_piles.levels[index] = level
	_piles.wall_hps[index] = _settings.wall_hp if level == Piles.WALL_LEVEL else 0.0


func _update(cells: Array[Vector2i], routing := _routing) -> void:
	routing.update(cells)
	FieldChecks.settle(routing)


func _matches_full_rebuild() -> bool:
	return FieldChecks.routings_match(_routing, _systems.routing(_routing.seeds), _map)


# The base and two rig-sized blocks of seed cells, the rigs at a bias.
func _several_seeds() -> Dictionary[Vector2i, int]:
	_settings.change("routing", "base_bias", 2.0)
	var seeds: Dictionary[Vector2i, int] = {}
	for cell in _map.base_cells():
		seeds[cell] = Miners.BASE
	for block: Array in [[Vector2i(1, 6), 1], [Vector2i(18, 17), 2]]:
		var origin: Vector2i = block[0]
		for y in 3:
			for x in 3:
				seeds[origin + Vector2i(x, y)] = block[1]
	return seeds
