extends GdUnitTestSuite

## Tumbles and jumps end at a running rig as they do at the base: perched on it if it has room,
## else beside it for a tumble, and a jumper never jumps over one.
##
## A 20×17 open field with the base in its north-east corner and a deposit at (15, 7), nearer
## the enemies than the base. Walls and the rig have 1000 HP, so nothing breaks through.

const BASE := Rect2i(18, 0, 2, 2)
const DEPOSIT := Vector2i(15, 7)
const RIG := Rect2i(DEPOSIT, MapData.DEPOSIT_SIZE)
const TOUGH_WALL := 1000.0
const HEIGHT := 17

var _settings: Settings
var _sim: Simulation
var _seen := {}
var _rig_id := Enemies.NONE


func before_test() -> void:
	var settings := TestSettings.without_swarm_spread()
	settings.change("run", "starting_gold", 5000)
	_settings = settings.for_next_run()
	_settings.change("enemies", "heading_offset", 0.0)
	_settings.change("piles", "wall_hp", TOUGH_WALL)
	_settings.change("rigs", "hp", 1000.0)
	_settings.change("overflow", "leak", 5.0)
	_settings.change("run", "base_power_area", 30)
	TestWaves.without_trickle(_settings)
	var rows: Array[String] = []
	for y in HEIGHT:
		rows.append(".".repeat(20))
	var deposits: Array[Dictionary] = [{"name": "d", "origin": DEPOSIT, "gold": 9, "aether": 0}]
	_sim = Simulation.new(_settings, TestMaps.from_rows(rows, BASE, [], deposits), 1)
	_sim.queue_command(Commands.Build.new(Buildings.RIG, DEPOSIT))
	_run(Routing.REBUILD_TICKS + 1)
	_rig_id = _sim.occupancy.building_at(DEPOSIT)
	assert_int(_sim.routing.seed_at(DEPOSIT)).is_equal(_rig_id)
	_seen = {}


func test_a_jumper_perches_on_a_running_rig_with_room() -> void:
	var id := _sim.enemies.spawn(Vector2(12.5, 8.5), _settings.enemy_hp, Enemies.Kind.JUMPER)

	_run_until_landed(id)

	assert_int(_sim.perches.perched_on(id)).is_equal(_rig_id)
	assert_bool(Rect2(RIG).has_point(_sim.enemies.positions[_sim.enemies.index_of(id)])).is_true()


func test_a_jumper_never_jumps_over_a_full_running_rig_and_attacks_it_from_the_ground() -> void:
	_settings.change("overflow", "perch_room", 0)
	var id := _sim.enemies.spawn(Vector2(12.5, 8.5), _settings.enemy_hp, Enemies.Kind.JUMPER)
	var hp := _sim.buildings.building(_rig_id).hp

	_run(3 * Simulation.TICKS_PER_SECOND)

	var index := _sim.enemies.index_of(id)
	assert_int(_sim.enemies.states[index]).is_equal(Enemies.State.WALKING)
	assert_object(_sim.jumps.jump(id)).is_null()
	assert_float(_sim.enemies.positions[index].x).is_less(float(DEPOSIT.x))
	assert_float(_sim.buildings.building(_rig_id).hp).is_less(hp)


func test_a_tumble_reaching_a_running_rig_with_room_perches_on_it() -> void:
	_settings.change("overflow", "fill_per_stalled", 10.0)
	_walls(DEPOSIT.x - 1)
	_crowd(80, Rect2(6, 1, 7, HEIGHT - 2))

	var tumble := _first_tumble_reaching_the_rig()

	assert_bool(tumble.perching).is_true()
	assert_int(tumble.target).is_equal(_rig_id)
	assert_bool(RIG.has_point(tumble.landing())).is_true()


func test_a_tumble_reaching_a_full_running_rig_ends_beside_it() -> void:
	# The wall line stands against the rig's west side. The rig has no room to perch on.
	_settings.change("overflow", "fill_per_stalled", 10.0)
	_settings.change("overflow", "perch_room", 0)
	_walls(DEPOSIT.x - 1)
	_crowd(80, Rect2(6, 1, 7, HEIGHT - 2))

	var tumble := _first_tumble_reaching_the_rig()

	# Beside the rig, nearest the rig cell the line reached: above or below it.
	var landing := tumble.landing()
	assert_bool(RIG.has_point(landing)).is_false()
	assert_bool(RIG.grow(1).has_point(landing)).is_true()
	assert_int(landing.x).is_equal(DEPOSIT.x)


# Ticks until a tumble starts whose straight line meets the rig, and returns it.
func _first_tumble_reaching_the_rig() -> Overflow.Tumble:
	for tick in 10 * Simulation.TICKS_PER_SECOND:
		_sim.tick()
		for started in _take_new_tumblers():
			var reaching := _sim.overflow.tumble(started)
			if RIG.has_point(reaching.cells[0] + Vector2i.RIGHT):
				return reaching
	fail("no tumble reached the rig")
	return null


# Ticks until the jumper with id [param id] next comes down from a jump, walking or perched.
func _run_until_landed(id: int) -> void:
	for tick in 20 * Simulation.TICKS_PER_SECOND:
		var was_jumping := _sim.enemies.states[_sim.enemies.index_of(id)] == Enemies.State.JUMPING
		_sim.tick()
		if was_jumping and _sim.jumps.jump(id) == null:
			return
	fail("the jumper never landed")


# Lands a wall on every cell of column [param x], then ticks until the fields have settled.
func _walls(x: int) -> void:
	var bodies := PackedVector2Array()
	for y in HEIGHT:
		for n in Piles.WALL_LEVEL:
			bodies.append(Vector2(x + 0.5, y + 0.5))
	_sim.piles.queue_bodies(Deaths.bodies_at(bodies))
	_sim.tick()
	while _sim.routing.is_settling():
		_sim.tick()


func _crowd(count: int, area: Rect2) -> void:
	var columns := ceili(sqrt(count))
	for n in count:
		var at := Vector2(n % columns + 0.5, n / columns + 0.5) / columns
		_sim.enemies.spawn(area.position + at * area.size, _settings.enemy_hp)


# The ids that started tumbling since the last call.
func _take_new_tumblers() -> Array[int]:
	var started: Array[int] = []
	for i in _sim.enemies.count:
		var id := _sim.enemies.ids[i]
		if _sim.overflow.is_tumbling(id) and not _seen.has(id):
			_seen[id] = true
			started.append(id)
	return started


func _run(ticks: int) -> void:
	for tick in ticks:
		_sim.tick()
