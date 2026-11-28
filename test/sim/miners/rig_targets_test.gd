extends GdUnitTestSuite

# Every running rig seeds the fields beside the base, so an enemy heads for whichever target is
# nearest by route. Switching a rig, cutting its power or losing it reseeds them, swapped in a
# rebuild's ticks later.

# A basin north of the corridor holds the deposit, opening through one mouth cell.
const ROWS: Array[String] = [
	"##################...###",
	"##################...###",
	"##################...###",
	"###################.####",
	"........................",
	"........................",
	"........................",
	"........................",
	"........................",
]
const DEPOSIT := Vector2i(18, 0)
const MOUTH := Vector2i(19, 3)
const BASE := Rect2i(8, 5, 2, 2)
# The middle of the E edge's five spawn cells.
const SPAWN_MIDDLE := Vector2i(23, 6)
const ARRIVAL_TICKS := 600

var _settings: Settings
var _sim: Simulation
var _targets: Array[PackedInt32Array]


func before_test() -> void:
	_settings = TestSettings.without_swarm_spread()
	_settings.change("enemies", "heading_offset", 0.0)
	TestWaves.without_trickle(_settings)
	var deposits: Array[Dictionary] = [
		{"name": "basin", "origin": DEPOSIT, "gold": 3, "aether": 0},
	]
	var edges: Array[String] = ["E"]
	_sim = Simulation.new(_settings, TestMaps.from_rows(ROWS, BASE, edges, deposits), 1)
	_sim.change_setting("run", "base_power_area", 30)
	_sim.run_state.add_gold(1000)
	_targets = []
	_sim.wave_targets.connect(func(ids: PackedInt32Array) -> void: _targets.append(ids))


func test_the_fields_reseed_a_rebuilds_ticks_after_a_rig_is_built() -> void:
	var swapped: Array[int] = []
	_sim.fields_changed.connect(func() -> void: swapped.append(_sim.tick_count))
	var rig := _build_rig()
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(Miners.BASE)

	_run(Routing.REBUILD_TICKS)

	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(rig)
	assert_int(_sim.routing.seed_at(DEPOSIT)).is_equal(rig)
	# Built at tick 0's drain; the rebuild started at its step 1 and swapped in 12 ticks on,
	# reported as that tick ends.
	assert_array(swapped).contains_exactly([Routing.REBUILD_TICKS + 1])
	assert_bool(FieldChecks.matches_full_rebuild(_sim)).is_true()


func test_an_enemy_heads_for_a_running_rig_nearer_by_route() -> void:
	var rig := _build_rig()
	_run(Routing.REBUILD_TICKS)

	_spawn_enemy()
	_run(ARRIVAL_TICKS)

	assert_float(_sim.buildings.building(rig).hp).is_less(150.0)
	assert_float(_sim.run_state.base_hp).is_equal(float(_settings.base_hp))


func test_an_enemy_heads_for_the_base_once_the_rig_is_switched_off() -> void:
	var rig := _build_rig()
	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	# Switched during the build's rebuild: its follow-up takes the rig back out.
	_run(2 * Routing.REBUILD_TICKS + 1)
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(Miners.BASE)

	_spawn_enemy()
	_run(ARRIVAL_TICKS)

	assert_float(_sim.buildings.building(rig).hp).is_equal(150.0)
	assert_float(_sim.run_state.base_hp).is_less(float(_settings.base_hp))


func test_an_enemy_heads_for_the_base_once_the_basins_mouth_is_walled() -> void:
	var rig := _build_rig()
	_run(Routing.REBUILD_TICKS)
	var bodies := PackedVector2Array()
	for n in Piles.WALL_LEVEL:
		bodies.append(MapData.centre_of(MOUTH))
	_sim.piles.queue_bodies(Deaths.bodies_at(bodies))
	_run(60)
	assert_int(_sim.piles.level(MOUTH)).is_equal(Piles.WALL_LEVEL)
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(Miners.BASE)

	_spawn_enemy()
	_run(ARRIVAL_TICKS)

	assert_float(_sim.buildings.building(rig).hp).is_equal(150.0)
	assert_float(_sim.run_state.base_hp).is_less(float(_settings.base_hp))


func test_a_dry_running_rig_still_draws_them() -> void:
	var rig := _build_rig()
	_sim.queue_command(Commands.SetPace.new(Miners.Pace.HIGH))
	# The deposit's 3 gold at 1.6 a second: under 2 s.
	_run(150)
	assert_bool(_sim.miners.is_dry(rig)).is_true()
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(rig)

	_spawn_enemy()
	_run(ARRIVAL_TICKS)

	assert_float(_sim.buildings.building(rig).hp).is_less(150.0)


func test_cutting_the_power_takes_the_rig_out_of_their_sights() -> void:
	var rig := _build_rig()
	_run(Routing.REBUILD_TICKS)

	_sim.change_setting("run", "base_power_area", 2)
	_run(Routing.REBUILD_TICKS + 1)

	assert_bool(_sim.miners.is_target(rig)).is_false()
	assert_int(_sim.routing.seed_at(DEPOSIT)).is_equal(Routing.NO_SEED)
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(Miners.BASE)


func test_a_destroyed_rig_reseeds_the_fields_to_the_base() -> void:
	var rig := _build_rig()
	_run(Routing.REBUILD_TICKS)

	_sim.buildings.damage(rig, 1000.0)
	_run(Routing.REBUILD_TICKS + 1)

	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(Miners.BASE)
	assert_bool(FieldChecks.matches_full_rebuild(_sim)).is_true()


func test_a_rebuild_swaps_in_on_time_with_bodies_landing_every_tick() -> void:
	var rig := _build_rig()
	for tick in Routing.REBUILD_TICKS:
		var cell := Vector2(4.5 + tick % 4, 8.5)
		_sim.piles.queue_bodies(Deaths.bodies_at(PackedVector2Array([cell])))
		_sim.tick()

	assert_bool(_sim.routing.is_rebuilding()).is_false()
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(rig)
	FieldChecks.settle(_sim.routing)
	assert_bool(FieldChecks.matches_full_rebuild(_sim)).is_true()


func test_switching_twice_during_a_rebuild_makes_one_follow_up() -> void:
	var rig := _build_rig()
	_run(3)
	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	_sim.tick()
	_sim.queue_command(Commands.SetRigSwitch.new(rig, true))
	_sim.tick()
	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	_sim.tick()
	var swaps: Array[int] = []
	_sim.fields_changed.connect(func() -> void: swaps.append(_sim.tick_count))

	_run(2 * Routing.REBUILD_TICKS)

	# The first rebuild swaps in at tick 12, its one follow-up 12 ticks later, each reported as
	# its tick ends.
	assert_array(swaps).contains_exactly([Routing.REBUILD_TICKS + 1, 2 * Routing.REBUILD_TICKS + 1])
	assert_int(_sim.miners.target_of(SPAWN_MIDDLE)).is_equal(Miners.BASE)


func test_a_decay_due_with_a_seed_change_joins_the_same_rebuild() -> void:
	var swaps: Array[int] = []
	_sim.fields_changed.connect(func() -> void: swaps.append(_sim.tick_count))
	_sim.decay_piles()

	var rig := _build_rig()
	_run(2 * Routing.REBUILD_TICKS)

	assert_array(swaps).contains_exactly([Routing.REBUILD_TICKS + 1])
	assert_int(_sim.routing.seed_at(DEPOSIT)).is_equal(rig)


func test_wave_targets_name_the_miner_the_coming_wave_heads_for() -> void:
	var rig := _build_rig()
	_sim.queue_command(Commands.SetPace.new(Miners.Pace.HIGH))
	_run(Routing.REBUILD_TICKS)
	_sim.waves.alert = 0.74
	_run(Simulation.TICKS_PER_SECOND * 2)
	assert_array(_targets).contains_exactly([PackedInt32Array([rig])])

	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	_run(Routing.REBUILD_TICKS + 1)

	assert_array(_sim.heading_for).contains_exactly([Miners.BASE])
	assert_array(_targets).contains_exactly(
		[PackedInt32Array([rig]), PackedInt32Array([Miners.BASE])]
	)


func _build_rig() -> int:
	_sim.queue_command(Commands.Build.new(Buildings.RIG, DEPOSIT))
	_sim.tick()
	return _sim.occupancy.building_at(DEPOSIT)


func _spawn_enemy() -> void:
	_sim.enemies.spawn(Vector2(22.5, 6.5), _settings.enemy_hp)


func _run(ticks: int) -> void:
	for tick in ticks:
		_sim.tick()
