extends GdUnitTestSuite

# A rig is a 3×3 building that covers a deposit exactly, one to a deposit. Other buildings can't
# cover a deposit's cells, so each deposit stays free for its rig.

const NEAR := Vector2i(6, 1)

var _sim: Simulation
var _rejections: Array[String]


func before_test() -> void:
	var rows: Array[String] = []
	for y in 10:
		rows.append("................")
	var deposits: Array[Dictionary] = [
		{"name": "near", "origin": NEAR, "gold": 720, "aether": 30},
	]
	var map := TestMaps.from_rows(rows, Rect2i(1, 5, 2, 2), [], deposits)
	_sim = Simulation.new(Settings.load_file(Settings.DEFAULTS_PATH).settings, map, 1)
	_sim.run_state.add_gold(1000)
	_rejections = []
	_sim.command_rejected.connect(func(reason: String) -> void: _rejections.append(reason))


func test_a_rig_built_exactly_on_a_deposit_costs_250_and_has_150_hp() -> void:
	_build(Buildings.RIG, NEAR)

	assert_array(_rejections).is_empty()
	var rig := _sim.buildings.building(_sim.occupancy.building_at(NEAR))
	assert_str(rig.kind).is_equal(Buildings.RIG)
	assert_int(rig.footprint.size()).is_equal(9)
	assert_float(rig.hp).is_equal(150.0)
	assert_int(_sim.run_state.gold).is_equal(1300 - 250)
	assert_int(_sim.perches.room(rig.id)).is_equal(18)


func test_a_rig_off_a_deposit_or_not_exactly_on_one_is_rejected() -> void:
	_build(Buildings.RIG, Vector2i(10, 1))
	_build(Buildings.RIG, NEAR + Vector2i(1, 0))
	_build(Buildings.RIG, NEAR + Vector2i(0, 1))

	var off := "build rig: not on a deposit"
	assert_array(_rejections).contains_exactly([off, off, off])
	assert_int(_sim.buildings.built.size()).is_equal(0)


func test_a_second_rig_on_the_same_deposit_is_rejected() -> void:
	_build(Buildings.RIG, NEAR)
	_build(Buildings.RIG, NEAR)

	assert_array(_rejections).contains_exactly(["build rig: occupied"])


func test_other_buildings_cannot_cover_a_deposit_cell() -> void:
	_build(Buildings.TOWER, NEAR + Vector2i(2, 2))
	_build(Buildings.PYLON, NEAR + Vector2i(1, 1))
	_build(Buildings.TOWER, NEAR + Vector2i(-1, 0))

	var reserved := "build %s: reserved for a rig"
	assert_array(_rejections).contains_exactly(
		[reserved % "tower", reserved % "pylon", reserved % "tower"]
	)


func test_a_rig_off_the_power_grid_is_rejected_as_off_the_grid() -> void:
	_sim.change_setting("run", "base_power_area", 2)
	_build(Buildings.RIG, NEAR)

	assert_array(_rejections).contains_exactly(["build rig: off the power grid"])


func _build(kind: StringName, origin: Vector2i) -> void:
	_sim.queue_command(Commands.Build.new(kind, origin))
	_sim.tick()
