extends GdUnitTestSuite

# A rig mines its deposit while it is running (switched on and powered), not dry and not under
# repair, at the pace, at half the base's rate, in its deposit's mix. Each rig mining as a wave
# starts adds to its size.

# On the base's grid, and off it: beyond the base's power area and the near rig's.
const NEAR := Vector2i(6, 1)
const FAR := Vector2i(20, 1)
const PYLON := Vector2i(12, 2)
# Minerals a second at High, by the defaults: 3.2 for the base, half that for a rig.
const RIG_RATE := 1.6

var _sim: Simulation
var _rejections: Array[String]
var _changed: Array[int]


func before_test() -> void:
	_sim = _make_sim(Vector2i(4200, 1400))


func test_a_running_rig_mines_half_the_base_rate_in_its_deposits_mix() -> void:
	var rig := _build_rig(NEAR)
	_set_pace(Miners.Pace.HIGH)
	_run(60)

	# The base: 3.2 a second, 75% gold. The rig: 1.6 a second, 720 gold to 30 Aether.
	var rig_gold := RIG_RATE * 720.0 / 750.0
	var rig_aether := RIG_RATE * 30.0 / 750.0
	assert_bool(_sim.miners.is_mining(rig)).is_true()
	assert_float(_sim.run_state.gold_mined).is_equal_approx(2.4 + rig_gold, 1e-6)
	assert_float(_sim.run_state.aether_mined).is_equal_approx(0.8 + rig_aether, 1e-6)
	assert_float(_sim.miners.remaining(rig).gold).is_equal_approx(720.0 - rig_gold, 1e-6)
	assert_float(_sim.miners.remaining(rig).aether).is_equal_approx(30.0 - rig_aether, 1e-6)
	assert_float(_sim.miners.gold_rate()).is_equal_approx(2.4 + rig_gold, 1e-6)
	assert_int(_sim.miners.mining_rigs()).is_equal(1)


func test_a_rig_switched_off_unpowered_or_at_off_mines_nothing() -> void:
	var rig := _build_rig(NEAR)
	_run(60)
	assert_float(_sim.miners.remaining(rig).gold).is_equal(720.0)

	_set_pace(Miners.Pace.HIGH)
	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	_run(60)
	assert_bool(_sim.miners.is_running(rig)).is_false()
	assert_float(_sim.miners.remaining(rig).gold).is_equal(720.0)

	_sim.queue_command(Commands.Build.new(Buildings.PYLON, PYLON))
	var far := _build_rig(FAR)
	_sim.buildings.damage(_sim.occupancy.building_at(PYLON), 1000.0)
	var left := _sim.miners.remaining(far).gold
	_run(60)
	assert_bool(_sim.buildings.building(far).powered).is_false()
	assert_bool(_sim.miners.is_running(far)).is_false()
	assert_bool(_sim.miners.is_mining(far)).is_false()
	assert_float(_sim.miners.remaining(far).gold).is_equal(left)


func test_a_switched_rig_mines_again_and_each_change_is_reported() -> void:
	var rig := _build_rig(NEAR)
	_set_pace(Miners.Pace.HIGH)
	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	_sim.tick()
	_sim.queue_command(Commands.SetRigSwitch.new(rig, true))
	_run(60)

	assert_bool(_sim.miners.is_running(rig)).is_true()
	assert_float(_sim.miners.remaining(rig).gold).is_less(720.0)
	assert_array(_changed).contains_exactly([rig, rig, rig])


func test_set_rig_switch_is_rejected_for_anything_but_a_rig() -> void:
	_sim.queue_command(Commands.SetRigSwitch.new(999, false))
	_sim.tick()

	assert_array(_rejections).contains_exactly(["rig switch: not a rig"])


func test_cutting_the_pylon_chain_stops_a_far_rig_mining() -> void:
	_sim.queue_command(Commands.Build.new(Buildings.PYLON, PYLON))
	var far := _build_rig(FAR)
	_set_pace(Miners.Pace.HIGH)
	_run(60)
	assert_bool(_sim.miners.is_running(far)).is_true()
	var mined := _sim.miners.remaining(far).gold

	_sim.buildings.damage(_sim.occupancy.building_at(PYLON), 1000.0)
	_run(60)

	assert_bool(_sim.miners.is_running(far)).is_false()
	assert_float(_sim.miners.remaining(far).gold).is_equal(mined)


func test_a_rig_under_repair_mines_nothing_adds_no_bonus_yet_stays_a_target() -> void:
	var rig := _build_rig(NEAR)
	# Straight to the system: the tick's repair step would set under_repair from the drones.
	_sim.miners.pace = Miners.Pace.HIGH
	_sim.buildings.under_repair[rig] = true
	_sim.miners.step()
	var left := _sim.miners.remaining(rig).gold

	var mined := _sim.miners.step()

	assert_float(_sim.miners.remaining(rig).gold).is_equal(left)
	assert_float(mined.gold).is_equal_approx(3.2 * 0.75 / 60.0, 1e-9)
	assert_bool(_sim.miners.is_running(rig)).is_true()
	assert_bool(_sim.miners.is_target(rig)).is_true()
	assert_int(_sim.miners.mining_rigs()).is_equal(0)

	_sim.buildings.under_repair.erase(rig)
	_sim.miners.step()
	assert_float(_sim.miners.remaining(rig).gold).is_less(left)


func test_a_rig_mining_as_a_wave_starts_adds_a_tenth_to_its_size() -> void:
	var without := _make_sim(Vector2i(4200, 1400))
	without.queue_command(Commands.SetPace.new(Miners.Pace.HIGH))
	without.queue_command(Commands.SendWave.new())
	without.tick()
	_build_rig(NEAR)
	_set_pace(Miners.Pace.HIGH)
	# Send wave waits for the fields the rig reseeded.
	_run(Routing.REBUILD_TICKS)
	_sim.queue_command(Commands.SendWave.new())

	var sizes: Array[int] = []
	_sim.wave_started.connect(
		func(_edges: PackedStringArray, size: int, _specials: Dictionary) -> void:
			sizes.append(size)
	)
	_sim.tick()

	# Wave 0 at High (×1.4), its roll fixed by the seed: one rig makes it ×1.5.
	var wave := _sim.waves.open_waves()[0]
	var plain := without.waves.open_waves()[0]
	assert_array(sizes).contains_exactly([_sim.waves.size_for(wave.threat, 1.5, 0)])
	assert_int(plain.size).is_equal(without.waves.size_for(plain.threat, 1.4, 0))
	assert_int(sizes[0]).is_greater(plain.size)


func test_a_dry_rig_stays_running_and_a_target_and_is_reported() -> void:
	_sim = _make_sim(Vector2i(4200, 1400), 3)
	var rig := _build_rig(NEAR)
	_set_pace(Miners.Pace.HIGH)
	# 3 minerals at 1.6 a second: under 2 s.
	_run(150)

	assert_bool(_sim.miners.is_dry(rig)).is_true()
	assert_bool(_sim.miners.is_mining(rig)).is_false()
	assert_bool(_sim.miners.is_running(rig)).is_true()
	assert_bool(_sim.miners.is_target(rig)).is_true()
	# Built, then dry.
	assert_array(_changed).contains_exactly([rig, rig])


func test_a_destroyed_rig_leaves_its_deposits_remainder_for_a_new_one() -> void:
	var rig := _build_rig(NEAR)
	_set_pace(Miners.Pace.HIGH)
	_run(60)
	var left := _sim.miners.remaining(rig).gold

	_sim.buildings.damage(rig, 1000.0)
	_sim.tick()
	_set_pace(Miners.Pace.OFF)
	var again := _build_rig(NEAR)

	assert_int(again).is_not_equal(rig)
	assert_float(_sim.miners.remaining(again).gold).is_equal_approx(left, 1e-9)
	assert_int(_sim.miners.mining_rigs()).is_equal(0)
	assert_array(_rejections).is_empty()


func test_with_the_base_dry_the_pace_is_settable_while_a_rig_can_mine() -> void:
	_sim = _make_sim(Vector2i(3, 1), 3)
	var rig := _build_rig(NEAR)
	_set_pace(Miners.Pace.HIGH)
	# The base's 4 minerals at 3.2 a second take 1.25 s; the rig's 3 at 1.6, under 2 s.
	_run(90)
	assert_bool(_sim.miners.is_dry(Miners.BASE)).is_true()
	assert_bool(_sim.miners.all_dry()).is_false()
	_set_pace(Miners.Pace.LOW)
	_sim.tick()
	assert_array(_rejections).is_empty()

	_run(600)
	assert_bool(_sim.miners.is_dry(rig)).is_true()
	assert_bool(_sim.miners.all_dry()).is_true()
	_set_pace(Miners.Pace.HIGH)
	_sim.tick()
	assert_array(_rejections).contains_exactly(["pace: every deposit is dry"])


func test_with_the_base_dry_a_switched_off_rig_leaves_the_pace_locked() -> void:
	_sim = _make_sim(Vector2i(3, 1))
	var rig := _build_rig(NEAR)
	_sim.queue_command(Commands.SetRigSwitch.new(rig, false))
	_set_pace(Miners.Pace.HIGH)
	_run(90)

	assert_bool(_sim.miners.all_dry()).is_true()


func _make_sim(base_deposit: Vector2i, near_gold := 720) -> Simulation:
	var rows: Array[String] = []
	for y in 12:
		rows.append("............................")
	var deposits: Array[Dictionary] = [
		{"name": "near", "origin": NEAR, "gold": near_gold, "aether": 30 if near_gold > 3 else 0},
		{"name": "far", "origin": FAR, "gold": 2000, "aether": 100},
	]
	var edges: Array[String] = ["S"]
	var map := TestMaps.from_rows(rows, Rect2i(1, 6, 2, 2), edges, deposits, base_deposit)
	var sim := Simulation.new(Settings.load_file(Settings.DEFAULTS_PATH).settings, map, 1)
	sim.run_state.add_gold(2000)
	_rejections = []
	_changed = []
	sim.command_rejected.connect(func(reason: String) -> void: _rejections.append(reason))
	sim.miner_changed.connect(func(id: int) -> void: _changed.append(id))
	return sim


# Builds a rig on the deposit at [param origin] and returns its id.
func _build_rig(origin: Vector2i) -> int:
	_sim.queue_command(Commands.Build.new(Buildings.RIG, origin))
	_sim.tick()
	return _sim.occupancy.building_at(origin)


func _set_pace(pace: Miners.Pace) -> void:
	_sim.queue_command(Commands.SetPace.new(pace))


func _run(ticks: int) -> void:
	for tick in ticks:
		_sim.tick()
