extends GdUnitTestSuite

# The fields are seeded from every target miner: the base's cells at 0 and each running rig's at
# routing.base_bias. A change of seeds rebuilds both fields on the worker threads, swapped in
# REBUILD_TICKS later; only one rebuild is in flight, and cells changed during it are kept and
# replayed once it swaps in.

const SENSIBLE := Routing.Route.SENSIBLE
const DIRECT := Routing.Route.DIRECT
const ROWS: Array[String] = [
	"............",
	"............",
	"............",
	"............",
]
const BASE := Rect2i(0, 1, 2, 2)
const RIG_ID := 7

var _settings: Settings
var _systems: TestSystems


func before_test() -> void:
	_settings = Settings.load_file(Settings.DEFAULTS_PATH).settings
	_systems = TestSystems.new(_settings, TestMaps.from_rows(ROWS, BASE))


func test_each_cell_leads_to_the_nearest_seed_and_names_it() -> void:
	var routing := _systems.routing(_seeds(Rect2i(9, 1, 3, 2)))

	for route: Routing.Route in [SENSIBLE, DIRECT]:
		assert_float(routing.value(route, Vector2i(9, 1))).is_equal(0.0)
		assert_float(routing.value(route, Vector2i(8, 1))).is_equal_approx(1.0, 1e-9)
		assert_float(routing.value(route, Vector2i(3, 1))).is_equal_approx(2.0, 1e-9)
		assert_vector(routing.parent(route, Vector2i(7, 1))).is_equal(Vector2i(8, 1))
		assert_vector(routing.parent(route, Vector2i(4, 1))).is_equal(Vector2i(3, 1))
	assert_int(routing.seed_at(Vector2i(10, 2))).is_equal(RIG_ID)
	assert_int(routing.seed_at(Vector2i(0, 1))).is_equal(Miners.BASE)
	assert_int(routing.seed_at(Vector2i(5, 1))).is_equal(Routing.NO_SEED)


func test_a_rig_built_on_its_seed_cells_costs_one_to_enter_like_the_base() -> void:
	var rig := Rect2i(9, 1, 3, 3)
	var deposits: Array[Dictionary] = [
		{"name": "d", "origin": rig.position, "gold": 9, "aether": 0}
	]
	_systems = TestSystems.new(_settings, TestMaps.from_rows(ROWS, BASE, [], deposits))
	_systems.run_state.add_gold(1000)
	assert_object(_systems.buildings.build(Buildings.RIG, rig.position)).is_not_null()

	var routing := _systems.routing(_seeds(rig))

	assert_float(routing.value(SENSIBLE, Vector2i(8, 1))).is_equal_approx(1.0, 1e-9)


func test_the_base_bias_is_added_at_every_rig_cell() -> void:
	_settings.change("routing", "base_bias", 3.0)

	var routing := _systems.routing(_seeds(Rect2i(9, 1, 3, 2)))

	assert_float(routing.value(SENSIBLE, Vector2i(9, 1))).is_equal(3.0)
	assert_float(routing.value(SENSIBLE, Vector2i(0, 1))).is_equal(0.0)
	# Halfway, the base wins: 5 steps to it, 3 + 3 to the rig.
	assert_float(routing.value(SENSIBLE, Vector2i(6, 1))).is_equal_approx(5.0, 1e-9)
	assert_vector(routing.parent(SENSIBLE, Vector2i(6, 1))).is_equal(Vector2i(5, 1))


func test_new_seeds_swap_in_after_the_rebuild_ticks() -> void:
	var routing := _systems.routing()

	routing.set_seeds(_seeds(Rect2i(9, 1, 3, 2)))
	var swaps := _advance(routing, Routing.REBUILD_TICKS - 1)
	assert_int(swaps).is_equal(0)
	assert_bool(routing.is_rebuilding()).is_true()
	assert_int(routing.seed_at(Vector2i(9, 1))).is_equal(Routing.NO_SEED)

	swaps = _advance(routing, 1)

	assert_int(swaps).is_equal(1)
	assert_bool(routing.is_rebuilding()).is_false()
	assert_int(routing.seed_at(Vector2i(9, 1))).is_equal(RIG_ID)
	assert_bool(_matches(routing, _systems.routing(_seeds(Rect2i(9, 1, 3, 2))))).is_true()


func test_two_seed_changes_in_flight_make_one_follow_up_rebuild() -> void:
	var routing := _systems.routing()
	routing.set_seeds(_seeds(Rect2i(9, 1, 3, 2)))
	_advance(routing, 3)
	routing.set_seeds(_seeds(Rect2i(9, 0, 3, 1)))
	routing.set_seeds(_seeds(Rect2i(6, 3, 3, 1)))

	var first := _advance(routing, Routing.REBUILD_TICKS - 3)
	assert_int(first).is_equal(1)
	assert_bool(routing.is_rebuilding()).is_true()
	var second := _advance(routing, Routing.REBUILD_TICKS)

	assert_int(second).is_equal(1)
	assert_bool(routing.is_rebuilding()).is_false()
	assert_bool(_matches(routing, _systems.routing(_seeds(Rect2i(6, 3, 3, 1))))).is_true()


func test_changes_during_a_rebuild_are_kept_and_replayed_once_it_swaps_in() -> void:
	var routing := _systems.routing()
	var seeds := _seeds(Rect2i(9, 1, 3, 2))
	routing.set_seeds(seeds)
	var landed := 0
	var swaps := 0

	# A body lands every tick; the rebuild still swaps in on time.
	for tick in Routing.REBUILD_TICKS:
		var cell := Vector2i(2 + tick % 6, 0)
		_systems.piles.levels[_systems.map.index_of(cell)] += 1
		landed += 1
		routing.update([cell] as Array[Vector2i])
		swaps += _advance(routing, 1)
		assert_bool(routing.is_settling()).is_equal(swaps == 1)

	assert_int(swaps).is_equal(1)
	FieldChecks.settle(routing)
	assert_bool(_matches(routing, _systems.routing(seeds))).is_true()
	assert_int(landed).is_equal(Routing.REBUILD_TICKS)


func _seeds(rig: Rect2i) -> Dictionary[Vector2i, int]:
	var seeds: Dictionary[Vector2i, int] = {}
	for cell in _systems.map.base_cells():
		seeds[cell] = Miners.BASE
	for y in range(rig.position.y, rig.end.y):
		for x in range(rig.position.x, rig.end.x):
			seeds[Vector2i(x, y)] = RIG_ID
	return seeds


# Advances [param routing]'s rebuild [param ticks] ticks; returns how many times it swapped in.
func _advance(routing: Routing, ticks: int) -> int:
	var swaps := 0
	for tick in ticks:
		if routing.advance_rebuild():
			swaps += 1
	return swaps


func _matches(routing: Routing, other: Routing) -> bool:
	return FieldChecks.routings_match(routing, other, _systems.map)
